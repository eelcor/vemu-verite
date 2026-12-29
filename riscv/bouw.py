#!/usr/bin/env python3
"""Vertaalt Quake (bron van id Software, GPL, in riscv/bron/quake) voor een kale RISC-V. Gebruik: bouw.py [gl] [kern] [bord] [v2] [uitvoermap]; met "gl" GLQuake met de tekenlaag voor de Verite, met "kern" voor een echte kern in simulatie, met "bord" GLQuake met geluid en toetsen voor de RISC-V op de 1768, met "v2" hetzelfde op de Voodoo 2, naar keuze met de Verite als rekenhulp

Nodig: LLVM met RISC-V en lld (brew install llvm lld). De bron halen: git clone --depth 1 https://github.com/id-Software/Quake riscv/bron/quake"""
import importlib.util, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
H = os.path.dirname(os.path.abspath(__file__)); W = H + "/bron/quake/WinQuake"
LL = next((p for p in (os.environ.get("LLVM", ""), "/opt/homebrew/opt/llvm/bin", "/usr/bin") if p and os.path.exists(p + "/clang")), "")
ARCH = ["--target=riscv32-unknown-elf", "-march=rv32imfd_zicsr", "-mabi=ilp32d"]
VLAG = ARCH + ["-O2", "-ffreestanding", "-fno-builtin", "-nostdlib", "-fno-strict-aliasing", "-fwrapv", "-ffp-contract=on", "-fcommon", "-std=gnu89", "-w", "-I" + H + "/libc", "-I" + H, "-I" + W]
KERN = """cd_null chase cl_demo cl_input cl_main cl_parse cl_tent cmd common console crc cvar host host_cmd in_null keys mathlib menu net_loop net_main net_none net_vcr pr_cmds pr_edict pr_exec
    snd_null sv_main sv_move sv_phys sv_user view wad world zone sbar""".split()
ZACHT = """d_edge d_fill d_init d_modech d_part d_polyse d_scan d_sky d_sprite d_surf d_vars d_zpoint draw model nonintel r_aclip r_alias r_bsp r_draw r_edge r_efrag r_light r_main r_misc r_part r_sky
    r_sprite r_surf r_vars screen""".split()


def bouw(uit, deel=ZACHT, eigen=("sys_rv", "vid_rv"), extra=(), naam="quake.elf", kern=KERN, bord="bord_qemu", kopie=()):
    os.makedirs(uit + "/o", exist_ok=True); paren = [((uit + "/o" if n in kopie else W) + "/%s.c" % n, n) for n in list(kern) + list(deel)] + [(H + "/%s.c" % n, os.path.basename(n)) for n in (*eigen, bord)] + [(H + "/libc/klein.c", "klein"), (H + "/start.s", "start")]
    def een(p):
        r = subprocess.run([LL + "/clang", *(ARCH if p[0].endswith(".s") else VLAG), *extra, *(["-std=gnu11"] if p[1] in ("klein", "bord_qemu", "bord_kern", "bord_1768", "gl_verite", "vrt_dos", "v2_dos", "gl_voodoo2", "proef", "proef_1768", "proef_v2") else []), "-c", p[0], "-o", uit + "/o/%s.o" % p[1]], capture_output=True, text=True)
        return p[1], r.returncode, r.stderr
    with ThreadPoolExecutor(6) as t: fout = [x for x in t.map(een, paren) if x[1]]
    if fout: raise SystemExit("\n".join("%s:\n%s" % (n, "\n".join(e.split("\n")[:12])) for n, _, e in fout[:8]) + "\n%d bestanden met fouten" % len(fout))
    lld = next(p for p in (LL + "/ld.lld", "/opt/homebrew/bin/ld.lld", "/usr/bin/ld.lld") if os.path.exists(p))
    ld = open(H + "/kern.ld").read()                             # op de 1768 is de eerste MB voor het tekstscherm; de host zet een sprong op 80000000
    if bord == "bord_1768": ld = ld.replace("ORIGIN = 0x80000000, LENGTH = 96M - 512", "ORIGIN = 0x80100000, LENGTH = 95M - 512"); assert "0x80100000" in ld
    open(uit + "/kern.ld", "w").write(ld)
    subprocess.run([lld, "-T", uit + "/kern.ld", "-o", uit + "/" + naam, *(uit + "/o/%s.o" % n for _, n in paren)], check=True); return uit + "/" + naam


GL = """gl_draw gl_mesh gl_model gl_refrag gl_rlight gl_rmain gl_rmisc gl_rsurf gl_screen gl_warp r_part""".split()
def bouw_proef(uit, bord="bord_qemu"): return bouw(uit, (), ("proef", "gl_verite"), (), "proef.elf", (), bord)
def bouw_gl(uit, bord="bord_qemu"): return bouw(uit + "/gl", GL, ("sys_rv", "vid_gl_rv", "gl_verite"), ("-DGLQUAKE", "-I" + W), "glquake.elf", bord=bord)

KLANK = [n for n in KERN if n != "snd_null"] + ["snd_dma", "snd_mem", "snd_mix"]; BORD = ("-DBORD_1768", "-DGV_FIFO", "-I" + H + "/../pc/quake")
def bouw_1768(uit): return bouw(uit + "/bord", GL, ("sys_rv", "snd_1768", "gl_verite", "../pc/quake/vid_vrt", "../pc/quake/vrt_dos"), ("-DGLQUAKE", "-I" + W, *BORD), "glquake.elf", KLANK, "bord_1768")
V2 = ("-DBORD_1768", "-I" + H + "/../pc/quake")
def dosbouw():
    """pc/quake/bouw.py: de snelle ingangen in de bron van Quake en muur_uc.h."""
    s = importlib.util.spec_from_file_location("dosbouw", H + "/../pc/quake/bouw.py"); m = importlib.util.module_from_spec(s); s.loader.exec_module(m); return m
def bouw_v2(uit):
    u = uit + "/v2"; os.makedirs(u + "/o", exist_ok=True); d = dosbouw(); d.microcode(u + "/o/muur_uc.h"); return bouw(u, GL, ("sys_rv", "snd_1768", "../pc/quake/gl_voodoo2", "../pc/quake/vid_v2", "../pc/quake/v2_dos"), ("-DGLQUAKE", "-I" + W, "-I" + u + "/o", *V2), "glquake.elf", KLANK, "bord_1768", d.herstelde_bron(u + "/o"))
def bouw_proef_v2(uit): os.makedirs(uit + "/o", exist_ok=True); dosbouw().microcode(uit + "/o/muur_uc.h"); return bouw(uit, (), ("proef_v2", "../pc/quake/gl_voodoo2", "../pc/quake/v2_dos"), ("-I" + uit + "/o", *V2), "proef.elf", (), "bord_1768")
def bouw_proef_1768(uit): return bouw(uit, (), ("proef_1768", "../pc/quake/vrt_dos"), BORD, "proef.elf", (), "bord_1768")


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if x not in ("gl", "kern", "bord", "v2")]; b = "bord_kern" if "kern" in sys.argv[1:] else "bord_qemu"; u = a[0] if a else H + "/uit"; print(bouw_v2(u) if "v2" in sys.argv[1:] else bouw_1768(u) if "bord" in sys.argv[1:] else bouw_gl(u, b) if "gl" in sys.argv[1:] else bouw(u, bord=b))
