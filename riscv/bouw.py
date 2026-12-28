#!/usr/bin/env python3
"""Vertaalt Quake (bron van id Software, GPL, in riscv/bron/quake) voor een kale RISC-V. Gebruik: bouw.py [gl] [kern] [uitvoermap]; met "gl" GLQuake met de tekenlaag voor de Verite, met "kern" voor een echte kern in simulatie

Nodig: LLVM met RISC-V en lld (brew install llvm lld). De bron halen: git clone --depth 1 https://github.com/id-Software/Quake riscv/bron/quake"""
import os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
H = os.path.dirname(os.path.abspath(__file__)); W = H + "/bron/quake/WinQuake"
LL = next((p for p in (os.environ.get("LLVM", ""), "/opt/homebrew/opt/llvm/bin", "/usr/bin") if p and os.path.exists(p + "/clang")), "")
ARCH = ["--target=riscv32-unknown-elf", "-march=rv32imfd_zicsr", "-mabi=ilp32d"]
VLAG = ARCH + ["-O2", "-ffreestanding", "-fno-builtin", "-nostdlib", "-fno-strict-aliasing", "-fwrapv", "-ffp-contract=on", "-fcommon", "-std=gnu89", "-w", "-I" + H + "/libc", "-I" + H, "-I" + W]
KERN = """cd_null chase cl_demo cl_input cl_main cl_parse cl_tent cmd common console crc cvar host host_cmd in_null keys mathlib menu net_loop net_main net_none net_vcr pr_cmds pr_edict pr_exec
    snd_null sv_main sv_move sv_phys sv_user view wad world zone sbar""".split()
ZACHT = """d_edge d_fill d_init d_modech d_part d_polyse d_scan d_sky d_sprite d_surf d_vars d_zpoint draw model nonintel r_aclip r_alias r_bsp r_draw r_edge r_efrag r_light r_main r_misc r_part r_sky
    r_sprite r_surf r_vars screen""".split()


def bouw(uit, deel=ZACHT, eigen=("sys_rv", "vid_rv"), extra=(), naam="quake.elf", kern=KERN, bord="bord_qemu"):
    os.makedirs(uit + "/o", exist_ok=True); paren = [(W + "/%s.c" % n, n) for n in list(kern) + list(deel)] + [(H + "/%s.c" % n, n) for n in (*eigen, bord)] + [(H + "/libc/klein.c", "klein"), (H + "/start.s", "start")]
    def een(p):
        r = subprocess.run([LL + "/clang", *(ARCH if p[0].endswith(".s") else VLAG), *extra, *(["-std=gnu11"] if p[1] in ("klein", "bord_qemu", "bord_kern", "gl_verite", "proef") else []), "-c", p[0], "-o", uit + "/o/%s.o" % p[1]], capture_output=True, text=True)
        return p[1], r.returncode, r.stderr
    with ThreadPoolExecutor(6) as t: fout = [x for x in t.map(een, paren) if x[1]]
    if fout: raise SystemExit("\n".join("%s:\n%s" % (n, "\n".join(e.split("\n")[:12])) for n, _, e in fout[:8]) + "\n%d bestanden met fouten" % len(fout))
    lld = next(p for p in (LL + "/ld.lld", "/opt/homebrew/bin/ld.lld", "/usr/bin/ld.lld") if os.path.exists(p))
    subprocess.run([lld, "-T", H + "/kern.ld", "-o", uit + "/" + naam, *(uit + "/o/%s.o" % n for _, n in paren)], check=True); return uit + "/" + naam


GL = """gl_draw gl_mesh gl_model gl_refrag gl_rlight gl_rmain gl_rmisc gl_rsurf gl_screen gl_warp r_part""".split()
def bouw_proef(uit, bord="bord_qemu"): return bouw(uit, (), ("proef", "gl_verite"), (), "proef.elf", (), bord)
def bouw_gl(uit, bord="bord_qemu"): return bouw(uit + "/gl", GL, ("sys_rv", "vid_gl_rv", "gl_verite"), ("-DGLQUAKE", "-I" + W), "glquake.elf", bord=bord)


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if x not in ("gl", "kern")]; b = "bord_kern" if "kern" in sys.argv[1:] else "bord_qemu"; u = a[0] if a else H + "/uit"; print(bouw_gl(u, b) if "gl" in sys.argv[1:] else bouw(u, bord=b))
