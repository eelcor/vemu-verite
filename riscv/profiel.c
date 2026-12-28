// SPDX-License-Identifier: GPL-2.0-or-later
/* Klein profiel voor QEMU: telt de instructies per stukje code en per soort. Gebruik: zie profiel.py. GPL-2.0-or-later (hoort bij QEMU). */
#include <inttypes.h>
#include <qemu-plugin.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
QEMU_PLUGIN_EXPORT int qemu_plugin_version = QEMU_PLUGIN_VERSION;
#define N (1u << 19)
static uint64_t tel[N]; static uint32_t code[N]; static const char *uit = "profiel.bin";
static void op(unsigned int cpu, void *p) { tel[(uintptr_t)p]++; }
static void blok(qemu_plugin_id_t id, struct qemu_plugin_tb *t) {
    for (size_t i = 0, n = qemu_plugin_tb_n_insns(t); i < n; i++) {
        struct qemu_plugin_insn *x = qemu_plugin_tb_get_insn(t, i); uint64_t a = (qemu_plugin_insn_vaddr(x) - 0x80000000u) / 4;
        if (a < N) { qemu_plugin_insn_data(x, &code[a], 4); qemu_plugin_register_vcpu_insn_exec_cb(x, op, QEMU_PLUGIN_CB_NO_REGS, (void *)(uintptr_t)a); }
    }
}
static void eind(qemu_plugin_id_t id, void *p) { FILE *f = fopen(uit, "wb"); if (!f) return; fwrite(tel, 8, N, f); fwrite(code, 4, N, f); fclose(f); }
QEMU_PLUGIN_EXPORT int qemu_plugin_install(qemu_plugin_id_t id, const qemu_info_t *info, int argc, char **argv) {
    if (argc) uit = strdup(argv[0] + (strncmp(argv[0], "uit=", 4) ? 0 : 4));
    qemu_plugin_register_vcpu_tb_trans_cb(id, blok); qemu_plugin_register_atexit_cb(id, eind, NULL); return 0;
}
