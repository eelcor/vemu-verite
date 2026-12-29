#!/usr/bin/env python3
"""Vertaalt GLQuake (bron van id Software, GPL, in riscv/bron/quake) voor DOS met de tekenlaag voor de Vérité, of met die voor de Voodoo 2. Gebruik: bouw.py [v2] [uitvoermap]
Nodig: DJGPP (github.com/andrewwutw/build-djgpp), in het PATH of via DJGPP=<map>. De bron halen: git clone --depth 1 https://github.com/id-Software/Quake riscv/bron/quake"""
import os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
H = os.path.dirname(os.path.abspath(__file__)); RV = os.path.normpath(H + "/../../riscv"); W = RV + "/bron/quake/WinQuake"
CC = (os.path.join(os.environ["DJGPP"], "bin", "") if "DJGPP" in os.environ else "") + "i586-pc-msdosdjgpp-"
VLAG = "-O2 -march=i486 -fomit-frame-pointer -ffast-math -fno-strict-aliasing -fwrapv -fcommon -fgnu89-inline -w -DGLQUAKE -DGV_FIFO".split() + ["-I" + H, "-I" + RV, "-I" + W, "-idirafter", RV + "/libc"]
QUAKE = """cd_null chase cl_demo cl_input cl_main cl_parse cl_tent cmd common console crc cvar host host_cmd in_dos keys mathlib menu net_loop net_main net_none net_vcr pr_cmds pr_edict pr_exec
    snd_dma snd_mem snd_mix snd_dos snd_gus sv_main sv_move sv_phys sv_user view wad world zone sbar sys_dos dos_v2 gl_draw gl_mesh gl_model gl_refrag gl_rlight gl_rmain gl_rmisc gl_rsurf gl_screen gl_warp r_part""".split()
ASM = "math worlda snd_mixa sys_dosa".split()


# De snelle ingangen van gl_voodoo2.c, in een kopie van de bron: (bestand, wat er staat, wat er komt)
MUUR = '''			v2_muur (s->polys->verts[0], s->polys->numverts, s->polys->flags, R_TextureAnimation (s->texinfo->texture)->gl_texturenum, lightmap_textures + s->lightmaptexturenum);
			return;
'''
KLAAR = '''
/* de verzamelde muren tekenen, met de lichtkaarten die veranderd zijn */
static void V2_Muren (void)
{
	int i;
	if (gl_mtexable) for (i=0 ; i<MAX_LIGHTMAPS && allocated[i][0] ; i++) if (lightmap_modified[i])
	{
		glRect_t *r = &lightmap_rectchange[i];
		lightmap_modified[i] = false;
		v2_licht (lightmap_textures + i, r->t, r->h, lightmaps + (i * BLOCK_HEIGHT + r->t) * BLOCK_WIDTH);
		r->l = BLOCK_WIDTH; r->t = BLOCK_HEIGHT; r->w = r->h = 0;
	}
	v2_stort ();
}
'''
MODEL = '''lastposenum = posenum;
	verts = (trivertx_t *)((byte *)paliashdr + paliashdr->posedata) + posenum * paliashdr->poseverts;
	order = (int *)((byte *)paliashdr + paliashdr->commands);
	while ((count = *order++))
	{
		i = count < 0; if (i) count = -count;
		v2_strook (i, count, (float *)order, (byte *)verts, shadedots, shadelight);
		order += 2 * count; verts += count;
	}
	return;
'''
HERSTEL = [("gl_rsurf", "		R_RenderDynamicLightmaps (s);\n		if (gl_mtexable) {\n", "		R_RenderDynamicLightmaps (s);\n		if (gl_mtexable) {\n" + MUUR), ("gl_rsurf", '#include "quakedef.h"\n', '#include "quakedef.h"\n#include "gl_voodoo2.h"\nstatic void V2_Muren (void);\n'),
    ("gl_rsurf", "	R_RecursiveWorldNode (cl.worldmodel->nodes);\n", "	R_RecursiveWorldNode (cl.worldmodel->nodes);\n	V2_Muren ();\n"), ("gl_rsurf", "	R_BlendLightmaps ();\n\n	glPopMatrix ();\n", "	V2_Muren ();\n	R_BlendLightmaps ();\n\n	glPopMatrix ();\n"),
    ("gl_rsurf", "	poly->numverts = lnumverts;\n\n}\n", "	poly->numverts = lnumverts;\n	poly->flags = v2_poly (poly->verts[0], lnumverts, fa->texinfo->texture->gl_texturenum);\n}\n" + KLAAR), ("gl_rsurf", "	memset (allocated, 0, sizeof(allocated));\n", "	memset (allocated, 0, sizeof(allocated));\n	v2_vrt_leeg ();\n"),
    ("gl_rmain", '#include "quakedef.h"\n', '#include "quakedef.h"\n#include "gl_voodoo2.h"\n'), ("gl_rmain", "lastposenum = posenum;\n", MODEL)]

def microcode(uit):
    """muur_uc.h: microcode/muur.s als tabel."""
    sys.path.insert(0, H + "/../../tools"); import vasm
    w, _ = vasm.assemble(open(H + "/../../microcode/muur.s").read()); n = max(w) // 4 + 1
    open(uit, "w").write("static const uint32_t MUUR_UC[] = { %s };\n" % ", ".join("0x%08x" % w.get(4 * i, 0) for i in range(0x40, n)))


def herstelde_bron(doel):
    """Kopieen van de bestanden van Quake waar de snelle ingangen in moeten; geeft hun namen."""
    k = {}
    for n, oud, nieuw in HERSTEL:
        k.setdefault(n, open(W + "/%s.c" % n, encoding="latin-1", newline="").read().replace("\r\n", "\n"))
        if k[n].count(oud) != 1: raise SystemExit("%s.c is anders dan verwacht (%d keer): %s" % (n, k[n].count(oud), oud[:60]))
        k[n] = k[n].replace(oud, nieuw)
    for n in k: open(doel + "/%s.c" % n, "w", encoding="latin-1").write(k[n])
    return list(k)


def bouw(uit, v2=0):
    os.makedirs(uit + "/o", exist_ok=True); los = [(H + "/vid_vrt.c", ["-std=gnu89"]), (H + "/vrt_dos.c", ["-std=gnu99"]), (RV + "/gl_verite.c", ["-std=gnu99"])]; kopie = {"sys_dos"}
    if v2:
        los = [(H + "/vid_v2.c", ["-std=gnu89"]), (H + "/v2_dos.c", ["-std=gnu99", "-I" + uit + "/o"]), (H + "/gl_voodoo2.c", ["-std=gnu99"])]; microcode(uit + "/o/muur_uc.h"); kopie |= set(herstelde_bron(uit + "/o"))
    s = open(W + "/sys_dos.c").read().replace("static qboolean\t\tisDedicated", "qboolean\t\tisDedicated")    # nieuwe compilers weigeren dit
    if v2:                                                                                           # Quake zet anders al het geheugen vast, en dan loopt malloc van de texturen vast
        oud = "quakeparms.membase = dos_getmaxlockedmem (&quakeparms.memsize);"
        if s.count(oud) != 1: raise SystemExit("sys_dos.c is anders dan verwacht")
        s = s.replace(oud, "quakeparms.membase = malloc (quakeparms.memsize = 32 << 20); if (!quakeparms.membase) Sys_Error (\"te weinig geheugen: probeer -mem 16\");")
    open(uit + "/o/sys_dos.c", "w").write(s)
    werk = [((uit + "/o" if n in kopie else W) + "/%s.c" % n, ["-std=gnu89"]) for n in QUAKE] + los + [(W + "/%s.s" % n, ["-x", "assembler-with-cpp"]) for n in ASM]; naam = lambda p: uit + "/o/" + os.path.basename(p).replace(".", "_") + ".o"
    def een(p): r = subprocess.run([CC + "gcc", *VLAG, *p[1], "-c", p[0], "-o", naam(p[0])], capture_output=True, text=True); return p[0], r.returncode, r.stderr
    with ThreadPoolExecutor(6) as t: fout = [x for x in t.map(een, werk) if x[1]]
    if fout: raise SystemExit("\n".join("%s:\n%s" % (n, "\n".join(e.split("\n")[:8])) for n, _, e in fout[:8]) + "\n%d bestanden met fouten" % len(fout))
    subprocess.run([CC + "gcc", "-o", uit + "/glqv.exe", *(naam(p) for p, _ in werk), "-lm"], check=True); doel = uit + ("/GL2S.EXE" if v2 else "/GLQVS.EXE"); subprocess.run([CC + "strip", "-o", doel, uit + "/glqv.exe"], check=True); return doel


if __name__ == "__main__": a = [x for x in sys.argv[1:] if x != "v2"]; v = "v2" in sys.argv[1:]; print(bouw(os.path.abspath(a[0]) if a else H + ("/uit_v2" if v else "/uit"), v))
