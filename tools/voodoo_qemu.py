#!/usr/bin/env python3
"""Onze Voodoo 2 (de RTL, met zSST) als PCI-kaart in QEMU, om de Glide van 3dfx erop te proberen.

  python3 tools/voodoo_qemu.py cc <map zSST> <map>     de RTL naar C++ (Verilator 5, $VERILATOR); de map krijgt ook de bestanden van Verilator zelf
  python3 tools/voodoo_qemu.py lib <map>               daar een bibliotheek van maken: <map>/voodoo.lib; mag op een andere computer
  python3 tools/voodoo_qemu.py start <map> <uit> [s]   GLQuake van qdos.img spelen (van derden), elke s seconden een beeld en het logboek in <uit>;
                                                       AANTAL=beelden, GL=sage|fxmesa kiest de OpenGL-laag, OPDRACHT= wat er getypt wordt
Met EEN=1 bij cc en start is het de Voodoo 1, om te vergelijken.
QEMU zelf: sh pc/qemu/bouw.sh. zSST, QDOS en Glide worden niet meegeleverd."""
import glob, os, shutil, subprocess, sys, time
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); D = os.path.join(R, "pc", "dos")


def cc(zsst, uit):
    os.makedirs(uit, exist_ok=True); sys.argv = ["x", "--niets"]; sys.path.insert(0, os.path.join(R, "tests")); import voodoo2_test as T
    T.bouw(zsst, uit, "voodoo_sim", ("voodoo_sim.sv",), ["--cc", "--threads", "1", "--no-assert", "-DSYNTHESIS", "--x-initial", "fast", "--x-assign", "fast", "--output-split", "8000", "--output-split-cfuncs", "400"], bool(os.environ.get("EEN")))
    v = subprocess.run([os.environ.get("VERILATOR", "verilator"), "--getenv", "VERILATOR_ROOT"], stdout=subprocess.PIPE, text=True).stdout.strip()
    shutil.copytree(os.path.join(v, "include"), uit + "/include", dirs_exist_ok=True)


def lib(map_):
    os.makedirs(map_ + "/o", exist_ok=True); inc = map_ + "/include"
    f = glob.glob(map_ + "/obj/*.cpp") + [inc + "/verilated.cpp", inc + "/verilated_threads.cpp", os.path.join(R, "pc/qemu/voodoo_model.cpp")]
    vlag = ["-std=c++17", "-O3", "-march=native", "-fPIC", "-w", "-I" + map_ + "/obj", "-I" + inc, "-I" + inc + "/vltstd", "-DVM_COVERAGE=0", "-DVM_SC=0", "-DVM_TRACE=0", "-DVM_TRACE_FST=0", "-DVM_TRACE_VCD=0", "-DVM_TIMING=0", "-DVL_TIME_CONTEXT"]
    from concurrent.futures import ThreadPoolExecutor
    def een(b): o = "%s/o/%s.o" % (map_, os.path.basename(b)); subprocess.run([os.environ.get("CXX", "c++")] + vlag + ["-c", b, "-o", o], check=True); return o
    with ThreadPoolExecutor(6) as p: o = list(p.map(een, f))
    subprocess.run([os.environ.get("CXX", "c++"), "-shared", "-o", map_ + "/voodoo.lib"] + o + ["-lpthread"], check=True)


def start(map_, uit, tussen="20"):
    import dos; from PIL import Image
    os.makedirs(uit, exist_ok=True); schijf = os.path.join(uit, "schijf.img"); d = bytearray(open(os.path.join(D, "qdos.img"), "rb").read())
    dos.zet(d, "D:QUAKE/GLIDE3X.DXE", open(os.path.join(D, "qdos/uit/voodoo", "sst1" if os.environ.get("EEN") else "cvg", "glide3x.dxe"), "rb").read())
    if (gl := os.environ.get("GL")): [dos.zet(d, "D:QUAKE/" + os.path.basename(f).upper(), open(f, "rb").read()) for f in glob.glob(os.path.join(D, "qdos/uit/opengl", gl, "*"))]
    open(schijf, "wb").write(d)
    pc = dos.Pc(schijf, voodoo=(map_ + "/voodoo.lib", os.path.join(uit, "toegang.txt")), mb=64)
    try:
        if not pc.wacht(60): raise SystemExit("DOS start niet")
        for x in ("d:", "cd quake", os.environ.get("OPDRACHT", "glq -nosound")): pc.typ(x + "\n"); time.sleep(2)
        for k in range(int(os.environ.get("AANTAL", "6"))):
            time.sleep(float(tussen)); p = os.path.join(uit, "beeld%02d" % k); print("\n".join(x for x in pc.scherm() if x.strip())[-900:] if k == 0 else "")
            try: pc.monitor("screendump %s.ppm voodoo" % p); i = Image.open(p + ".ppm"); i.load(); i.save(p + ".png"); os.remove(p + ".ppm"); print(p, i.size, len(i.convert("RGB").getcolors(1 << 24)), "kleuren")
            except Exception as e: print("beeld", k, repr(e))
        print("tekstscherm:", *[x for x in pc.scherm() if x.strip()][-22:], sep="\n")
    finally: pc.stop()


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) < 2 or a[0] not in ("cc", "lib", "start"): raise SystemExit(__doc__)
    b = [os.path.abspath(x) for x in (a[1:3] if a[0] != "lib" else a[1:2])]; {"cc": cc, "lib": lib, "start": start}[a[0]](*b, *a[3:])
