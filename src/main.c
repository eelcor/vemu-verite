/* vemu - opdrachtregel voor de Vérité-emulator.
 *   vemu [opties]
 *     --rom bestand          BIOS-ROM laden op 0xFFFE0000 (big-endian, ruw)
 *     --load bestand@adres   ruw bestand in lokaal geheugen laden
 *     --start adres          pc zetten en HoldRISC loslaten (zonder ROM)
 *     --fifo hex,hex,...     woorden in de invoer-FIFO zetten (host -> RISC)
 *     --max n                maximaal aantal instructies (standaard 10 miljoen)
 *     --trace                elke instructie tonen
 *     --trilog bestand       driehoeken uit 'tri' wegschrijven
 *     --commit bestand       logboek per instructie om de RTL mee te vergelijken (tools/rtl_cmp.py)
 *     --strict               stoppen bij onbekende of niet-gedocumenteerde opcodes
 *     --dis bestand[@adres]  alleen disassembleren (big-endian woorden)
 *     --hist bestand         opcode-statistiek van een (microcode)bestand
 *     --elf bestand          microcode-ELF laden (segmenten, symbolen) en starten op de entry
 *     --elf-dis bestand      .text van een microcode-ELF disassembleren met labels
 *     --dump adres,n         na afloop n woorden geheugen tonen
 *     --fifo-file bestand    opdrachtstroom (hexwoorden) doorgeven terwijl de FIFO leegloopt
 *     --memdump f@adres,n    na afloop n bytes geheugen naar bestand f schrijven
 */
#include "verite.h"
#include <stdlib.h>
#include <string.h>

static uint8_t *slurp(const char *f, size_t *n) {
    FILE *fp = fopen(f, "rb"); if (!fp) { perror(f); exit(1); }
    fseek(fp, 0, SEEK_END); *n = ftell(fp); fseek(fp, 0, SEEK_SET);
    uint8_t *b = malloc(*n + 4); if (fread(b, 1, *n, fp) != *n) { perror(f); exit(1); } fclose(fp); return b;
}
/* ---- ELF (32-bit, big-endian) laden: segmenten, entry en symbolen ---- */
typedef struct { uint32_t addr; char *name; } sym_t;
static sym_t *syms; static int nsyms;
static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }
static uint16_t be16(const uint8_t *p) { return (uint16_t)(p[0] << 8 | p[1]); }
static int symcmp(const void *a, const void *b) { uint32_t x = ((const sym_t *)a)->addr, y = ((const sym_t *)b)->addr; return x < y ? -1 : x > y; }
static const char *symlookup(uint32_t addr, uint32_t *off) {
    int lo = 0, hi = nsyms - 1, best = -1;
    while (lo <= hi) { int m = (lo + hi) / 2; if (syms[m].addr <= addr) { best = m; lo = m + 1; } else hi = m - 1; }
    if (best < 0) return NULL;
    while (best > 0 && syms[best - 1].addr == syms[best].addr) best--;   /* eerste naam op dit adres */
    *off = addr - syms[best].addr; return syms[best].name;
}
static uint32_t load_elf(vrt_t *v, const char *f, uint32_t *text_lo, uint32_t *text_hi) {
    size_t n; uint8_t *b = slurp(f, &n);
    if (n < 52 || memcmp(b, "\177ELF", 4) || b[4] != 1 || b[5] != 2) { fprintf(stderr, "%s: geen 32-bit big-endian ELF\n", f); exit(1); }
    uint32_t entry = be32(b + 24), phoff = be32(b + 28), shoff = be32(b + 32);
    uint16_t phnum = be16(b + 44), shnum = be16(b + 48), shstr = be16(b + 50);
    for (int k = 0; k < phnum; k++) {
        const uint8_t *ph = b + phoff + 32 * k;
        if (be32(ph) != 1) continue;                                   /* PT_LOAD */
        uint32_t off = be32(ph + 4), va = be32(ph + 8), fsz = be32(ph + 16), msz = be32(ph + 20);
        for (uint32_t q = 0; q < msz; q++) vrt_mem_w(v, va + q, q < fsz ? b[off + q] : 0, 1);
    }
    const uint8_t *shs = b + shoff; const char *names = (const char *)b + be32(shs + 40 * shstr + 16);
    for (int k = 0; k < shnum; k++) {
        const uint8_t *sh = shs + 40 * k;
        if (!strcmp(names + be32(sh), ".text")) { *text_lo = be32(sh + 12); *text_hi = *text_lo + be32(sh + 20); }
        if (be32(sh + 4) == 2) {                                       /* SHT_SYMTAB */
            const uint8_t *st = b + be32(sh + 16); uint32_t cnt = be32(sh + 20) / 16;
            const char *str = (const char *)b + be32(shs + 40 * be32(sh + 24) + 16);
            syms = realloc(syms, (nsyms + cnt) * sizeof *syms);
            for (uint32_t q = 0; q < cnt; q++) {
                const uint8_t *e = st + 16 * q; const char *nm = str + be32(e);
                int type = e[12] & 15;
                if (!*nm || nm[0] == '.' || nm[0] == '_' || type > 2) continue;
                syms[nsyms].addr = be32(e + 4); syms[nsyms].name = strdup(nm); nsyms++;
            }
        }
    }
    qsort(syms, nsyms, sizeof *syms, symcmp);
    v->symname = symlookup;
    return entry;
}

static const char *stname(int s) {
    static const char *n[] = { "loopt", "wacht op invoer-FIFO", "wacht op uitvoer-FIFO", "halt", "vastgehouden (HoldRISC)", "trap (onbekende opcode)" };
    return (s >= 0 && s <= 5) ? n[s] : "?";
}
int main(int argc, char **argv) {
    uint32_t mb = 4;                                                     /* --mem N: megabytes kaartgeheugen (de chip kan er 16 aan) */
    FILE *uitvoer = NULL;
    for (int k = 1; k + 1 < argc; k++) if (!strcmp(argv[k], "--mem")) mb = (uint32_t)strtoul(argv[k + 1], 0, 0);
    if (mb < 1 || mb > 16) { fprintf(stderr, "--mem: 1 tot 16\n"); return 1; }
    vrt_t *v = vrt_new(mb << 20);
    uint64_t max = 10000000; uint32_t dump_a = 0, dump_n = 0; int started = 0;
    uint32_t *stream = NULL; size_t nstream = 0, pstream = 0;           /* --fifo-file */
    const char *memdump = NULL; uint32_t md_a = 0, md_n = 0;
    for (int k = 1; k < argc; k++) {
        char *a = argv[k], *arg = (k + 1 < argc) ? argv[k + 1] : NULL;
        if (!strcmp(a, "--rom")) { size_t n; uint8_t *b = slurp(arg, &n); memcpy(v->rom, b, n > VRT_ROM_SIZE ? VRT_ROM_SIZE : n); k++; }
        else if (!strcmp(a, "--load")) { char *at = strchr(arg, '@'); uint32_t ad = at ? strtoul(at + 1, 0, 0) : 0; if (at) *at = 0;
            size_t n; uint8_t *b = slurp(arg, &n); for (size_t q = 0; q < n; q++) vrt_mem_w(v, ad + q, b[q], 1); k++; }
        else if (!strcmp(a, "--mem")) k++;                             /* al verwerkt */
        else if (!strcmp(a, "--start")) { vrt_set_pc(v, strtoul(arg, 0, 0));
            vrt_io_write(v, 0x48, 0, 1); started = 1; k++; }
        else if (!strcmp(a, "--fifo")) { char *t = strtok(arg, ","); while (t) { vrt_io_write(v, 0x00, strtoul(t, 0, 16), 4); t = strtok(0, ","); } k++; }
        else if (!strcmp(a, "--fifo-file")) {                         /* hexwoorden, gestreamd terwijl de FIFO leegloopt */
            FILE *fp = fopen(arg, "r"); if (!fp) { perror(arg); return 1; } unsigned w;
            while (fscanf(fp, "%x", &w) == 1) { stream = realloc(stream, (nstream + 1) * 4); stream[nstream++] = w; }
            fclose(fp); k++; }
        else if (!strcmp(a, "--uitvoer")) { uitvoer = fopen(arg, "w"); if (!uitvoer) { perror(arg); return 1; } k++; }   /* host leest de uitvoer-FIFO leeg: hexwoorden */
        else if (!strcmp(a, "--memdump")) {                           /* bestand@adres,lengte: ruw geheugen wegschrijven */
            char *at = strchr(arg, '@'); *at = 0; memdump = arg; md_a = strtoul(at + 1, 0, 0);
            md_n = strtoul(strchr(at + 1, ',') + 1, 0, 0); k++; }
        else if (!strcmp(a, "--max")) { max = strtoull(arg, 0, 0); k++; }
        else if (!strcmp(a, "--trace")) v->trace = stdout;
        else if (!strcmp(a, "--commit")) { v->commit = fopen(arg, "w"); v->commit_store = 2; if (!v->commit) { perror(arg); return 1; } k++; }
        else if (!strcmp(a, "--strict")) v->strict = 1;
        else if (!strcmp(a, "--trilog")) { v->trilog = fopen(arg, "w"); k++; }
        else if (!strcmp(a, "--dump")) { dump_a = strtoul(arg, 0, 0); char *c = strchr(arg, ','); dump_n = c ? strtoul(c + 1, 0, 0) : 16; k++; }
        else if (!strcmp(a, "--elf") || !strcmp(a, "--elf-dis")) {
            uint32_t lo = 0, hi = 0, e = load_elf(v, arg, &lo, &hi);
            if (!strcmp(a, "--elf-dis")) {
                for (uint32_t pc = lo; pc < hi; pc += 4) {
                    uint32_t off = 0, w = vrt_mem_r(v, pc, 4); const char *sym = symlookup(pc, &off); char t[96];
                    if (sym && !off) printf("\n%s:\n", sym);
                    vrt_disasm(w, pc, t, sizeof t); printf("  %08x: %08x  %s\n", pc, w, t);
                }
                return 0;
            }
            printf("ELF geladen: entry 0x%x, .text 0x%x-0x%x, %d symbolen\n", e, lo, hi, nsyms);
            vrt_set_pc(v, e); vrt_io_write(v, 0x48, 0, 1); started = 1; k++; }
        else if (!strcmp(a, "--dis") || !strcmp(a, "--hist")) {
            int hist = !strcmp(a, "--hist"); char *at = strchr(arg, '@'); uint32_t base = at ? strtoul(at + 1, 0, 0) : 0; if (at) *at = 0;
            size_t n; uint8_t *b = slurp(arg, &n); unsigned h[256] = {0}, unk = 0;
            for (size_t q = 0; q + 3 < n; q += 4) {
                uint32_t w = (uint32_t)b[q] << 24 | b[q+1] << 16 | b[q+2] << 8 | b[q+3]; char t[96];
                vrt_disasm(w, base + q, t, sizeof t);
                if (hist) { h[w >> 24]++; unk += !strncmp(t, ".word", 5); }
                else printf("%08x: %08x  %s\n", (unsigned)(base + q), w, t);
            }
            if (hist) { printf("%zu woorden, %u niet te decoderen (%.1f%%)\nopcode  aantal  voorbeeld\n", n / 4, unk, 100.0 * unk / (n / 4 ? n / 4 : 1));
                for (int o = 0; o < 256; o++) if (h[o]) { char t[96]; vrt_disasm((uint32_t)o << 24, 0, t, sizeof t); printf("  %02x  %7u  %s\n", o, h[o], t); } }
            return 0;
        }
        else { fprintf(stderr, "onbekende optie %s\n", a); return 1; }
    }
    if (!started) vrt_io_write(v, 0x48, 0, 1);       /* HoldRISC los: start op de resetvector in de ROM */
    int s;
    for (;;) {
        while (pstream < nstream && vrt_io_read(v, 0x40, 1) > 0) vrt_io_write(v, 0x00, stream[pstream++], 4);
        /* zolang er nog woorden zijn in stukjes: microcode mag ook FIFOInRdy in Flag blijven bekijken */
        uint64_t n0 = v->instret, chunk = pstream < nstream && max > 256 ? 256 : max;
        s = vrt_run(v, chunk); max -= v->instret - n0;
        if (uitvoer) {
            while (vrt_io_read(v, 0x41, 1)) fprintf(uitvoer, "%08x\n", vrt_io_read(v, 0x00, 4));
            if (max && s == VRT_STALL_FIFO_OUT) continue;
        }
        if (max && pstream < nstream && (s == VRT_STALL_FIFO_IN || s == VRT_RUN)) continue;
        if (max && chunk < max && s == VRT_RUN) continue;
        break;
    }
    if (uitvoer) fclose(uitvoer);
    if (v->commit) {
        fprintf(v->commit, "Z %04x %02x %02x %08x %04x %08x %08x %08x\n", v->seg & 0x7777, v->clip, v->scale, v->seed, v->seedidx, v->flag, v->drawctl, v->riscintr);
        fclose(v->commit); v->commit = NULL;
    }
    if (nstream) printf("opdrachtstroom: %zu van %zu woorden verwerkt\n", pstream - (size_t)v->fin_cnt, nstream);
    printf("status: %s na %llu instructies, pc=%08x", stname(s), (unsigned long long)v->instret, v->pc);
    if (s == VRT_HALTED) printf(", halt-oorzaak 0x%x", v->halt_cause);
    if (s == VRT_TRAP) printf(", opcode %08x op %08x", v->trap_op, v->trap_pc);
    printf("\nuitvoer-FIFO (%d):", v->fout_cnt);
    while (vrt_io_read(v, 0x41, 1)) printf(" %08x", vrt_io_read(v, 0x00, 4));
    printf("\ndraws=%llu pixels=%llu tri=%llu fills=%llu niet-geimplementeerd=%llu\n", (unsigned long long)v->draws, (unsigned long long)v->pixels, (unsigned long long)v->tris, (unsigned long long)v->fills, (unsigned long long)v->unimpl);
    if (v->symname) { uint32_t off = 0; const char *sm = v->symname(v->pc, &off); if (sm) printf("pc staat in %s+0x%x\n", sm, off); }
    printf("registers %%128..%%143:");
    for (int r = 0; r < 16; r++) printf("%s%08x", r % 8 ? " " : "\n  ", v->gpr[r]);
    printf("\n");
    for (uint32_t q = 0; q < dump_n; q++) printf("%s%08x", q % 8 ? " " : q ? "\n  " : "geheugen:\n  ", vrt_mem_r(v, dump_a + 4 * q, 4));
    if (dump_n) printf("\n");
    if (memdump) { FILE *fp = fopen(memdump, "wb"); for (uint32_t q = 0; q < md_n; q++) fputc((int)vrt_mem_r(v, md_a + q, 1), fp); fclose(fp); }
    if (v->trilog) fclose(v->trilog);
    vrt_free(v);
    return 0;
}
