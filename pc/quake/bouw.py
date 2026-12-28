#!/usr/bin/env python3
"""Vertaalt GLQuake (bron van id Software, GPL, in riscv/bron/quake) voor DOS met de tekenlaag voor de Vérité. Gebruik: bouw.py [uitvoermap]
Nodig: DJGPP (github.com/andrewwutw/build-djgpp), in het PATH of via DJGPP=<map>. De bron halen: git clone --depth 1 https://github.com/id-Software/Quake riscv/bron/quake"""
import os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
H = os.path.dirname(os.path.abspath(__file__)); RV = os.path.normpath(H + "/../../riscv"); W = RV + "/bron/quake/WinQuake"
CC = (os.path.join(os.environ["DJGPP"], "bin", "") if "DJGPP" in os.environ else "") + "i586-pc-msdosdjgpp-"
VLAG = "-O2 -march=i486 -fomit-frame-pointer -ffast-math -fno-strict-aliasing -fwrapv -fcommon -fgnu89-inline -w -DGLQUAKE -DGV_FIFO".split() + ["-I" + H, "-I" + RV, "-I" + W, "-idirafter", RV + "/libc"]
QUAKE = """cd_null chase cl_demo cl_input cl_main cl_parse cl_tent cmd common console crc cvar host host_cmd in_dos keys mathlib menu net_loop net_main net_none net_vcr pr_cmds pr_edict pr_exec
    snd_dma snd_mem snd_mix snd_dos snd_gus sv_main sv_move sv_phys sv_user view wad world zone sbar sys_dos dos_v2 gl_draw gl_mesh gl_model gl_refrag gl_rlight gl_rmain gl_rmisc gl_rsurf gl_screen gl_warp r_part""".split()
ASM = "math worlda snd_mixa sys_dosa".split()


def bouw(uit):
    os.makedirs(uit + "/o", exist_ok=True); los = [(H + "/vid_vrt.c", ["-std=gnu89"]), (H + "/vrt_dos.c", ["-std=gnu99"]), (RV + "/gl_verite.c", ["-std=gnu99"])]
    s = open(W + "/sys_dos.c").read().replace("static qboolean\t\tisDedicated", "qboolean\t\tisDedicated"); open(uit + "/o/sys_dos.c", "w").write(s)    # nieuwe compilers weigeren dit
    werk = [((uit + "/o" if n == "sys_dos" else W) + "/%s.c" % n, ["-std=gnu89"]) for n in QUAKE] + los + [(W + "/%s.s" % n, ["-x", "assembler-with-cpp"]) for n in ASM]; naam = lambda p: uit + "/o/" + os.path.basename(p).replace(".", "_") + ".o"
    def een(p): r = subprocess.run([CC + "gcc", *VLAG, *p[1], "-c", p[0], "-o", naam(p[0])], capture_output=True, text=True); return p[0], r.returncode, r.stderr
    with ThreadPoolExecutor(6) as t: fout = [x for x in t.map(een, werk) if x[1]]
    if fout: raise SystemExit("\n".join("%s:\n%s" % (n, "\n".join(e.split("\n")[:8])) for n, _, e in fout[:8]) + "\n%d bestanden met fouten" % len(fout))
    subprocess.run([CC + "gcc", "-o", uit + "/glqv.exe", *(naam(p) for p, _ in werk), "-lm"], check=True); subprocess.run([CC + "strip", "-o", uit + "/GLQVS.EXE", uit + "/glqv.exe"], check=True); return uit + "/GLQVS.EXE"


if __name__ == "__main__": print(bouw(sys.argv[1] if len(sys.argv) > 1 else H + "/uit"))
