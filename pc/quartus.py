#!/usr/bin/env python3
"""Zet een Quartus-project klaar voor de 1768 met de z86, de Vérité, DDR4 en de demo in de ROM.

Gebruik: python3 pc/quartus.py <map z86> <uitvoermap> [<map z86_pc> [vrt] [vol] [klok=MHz] [voodoo=<map zSST>] [voodoo2] [geluid]]
`vol` neemt de volledige z86 in plaats van de kleine. `klok=80` geeft de DOS-pc een eigen klok uit een PLL (eerst pc_pll.py draaien) in plaats van 50 MHz.
Met `vrt` erachter hangt de Vérité als PCI-kaart aan de DOS-pc (macro VRTPCI). Met de map van z86_pc erbij wordt het de DOS-pc (pc_dos.sv) naast de Vérité, in plaats van de kleine pc.
Met `voodoo=` (samen met `vrt`) komt er een Voodoo 1 naast (macro VOODOO); de bron van zSST is Apache-2.0 en wordt niet meegeleverd.
Met `voodoo2` erbij is dat een Voodoo 2 (macro VOODOO2): zelf driehoeken opzetten, twee textuureenheden en 12 MB. Zie ronde 57.
Met `geluid` krijgt de DOS-pc een Sound Blaster 16 (macro GELUID); de bron daarvan zit in z86_pc.
Eerst `make microcode-rtl` in de map van z86; vereist yasm
Daarna in de uitvoermap, op een machine met Quartus Pro: ip/emif maken met ddr4_ip.py, en verite_1768 synthetiseren.
De geheugenaanwijzingen van z86 zijn voor Xilinx; die worden hier vertaald, net als in fpga1768/proef_z86.py.
"""
import glob, os, re, shutil, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
sys.path.insert(0, os.path.join(R, "pc"))
import pc_demo
from z86_herstel import herstel
bron, uit = sys.argv[1:3]; chipset = sys.argv[3] if len(sys.argv) > 3 else None; opties = sys.argv[4:]; vrt = "vrt" in opties; vol = "vol" in opties; klok = next((o[5:] for o in opties if o.startswith("klok=")), None);
voodoo = next((o[7:] for o in opties if o.startswith("voodoo=")), None)
geluid = "geluid" in opties; voodoo2 = "voodoo2" in opties
if voodoo2: os.environ["VOODOO2"] = "1"                      # voor zsst_herstel.py
assert all(o in ("vrt", "vol", "geluid", "voodoo2") or o.startswith(("klok=", "voodoo=")) for o in opties) and (vrt or not voodoo) and (voodoo or not voodoo2); os.makedirs(uit)                      # moet nieuw zijn
VERTAAL = {"distributed": "MLAB, no_rw_check", "block": "M20K", "ultra": "M20K"}; namen = []
os.makedirs(f"{uit}/z86")
for r in [r for r in open(f"{bron}/rtl/files.f").read().split() if r.endswith(".sv")]:
    t = re.sub(r'\b(ram|rom)_style\s*=\s*"(\w+)"', lambda m: '%sstyle = "%s"' % (m[1], VERTAAL[m[2]]), herstel(r, open(f"{bron}/{r}").read())).replace('".build/microcode-rtl"', '"."')
    if "l1_dcache" in r: t = re.sub(r'\(\* extract_reset = "no" \*\) logic (\[[^\]]+\])\s+(\w+)\s*\[(\w+)\];', r"logic [\3-1:0]\1 \2;", t)
    n = "z86/" + r.replace(".build/", "").replace("/", "_"); open(f"{uit}/{n}", "w").write(t); namen.append(n)
for f in glob.glob(f"{bron}/.build/microcode-rtl/*.mem"): shutil.copy(f, uit)
os.makedirs(f"{uit}/rtl"); os.makedirs(f"{uit}/pc")
for f in glob.glob(f"{R}/rtl/*.sv"): shutil.copy(f, f"{uit}/rtl")
EIGEN = ("ide_schijf.sv", "toetsenbord.sv", "vga.sv", "pc_dos.sv") + (("vrt_host.sv",) if vrt else ()) + (("klokkies.sv",) if klok else ()) + (("voodoo_host.sv", "voodoo.sv") if voodoo else ()) + (("voodoo2_voor.sv",) if voodoo2 else ()) + (("geluid.sv",) if geluid else ()) if chipset else ("pc_klein.sv", "vrt_host.sv")
for f in EIGEN + ("pc.sdc",): shutil.copy(f"{R}/pc/{f}", f"{uit}/pc")
shutil.copy(f"{R}/pc/draai.sh", uit); os.chmod(f"{uit}/draai.sh", 0o755); shutil.copy(f"{R}/pc/bewaakt.sh", uit)
for f in glob.glob(f"{R}/fpga1768/*.*"):
    if os.path.isfile(f): shutil.copy(f, uit)
if chipset:
    for r in ("iobus_adapter.sv", "pic_inta_bridge.sv", "soc/pic.v", "soc/pit_counter.v", "soc/pit.v", "soc/rtc.v", "common/simple_ram.v"):
        t = open(f"{chipset}/rtl/pc/{r}").read().replace('ram_style = "block"', 'ramstyle = "M20K, no_rw_check"')
        if r.endswith("rtc.v"): t, k = re.subn(r"initial begin\s*if \(\$value\$plusargs.*?\n    end\s*end\n", "", t, flags=re.S); assert k == 1     # alleen voor simulatie
        n = "z86/pc_" + os.path.basename(r).replace(".v", ".sv") if r.endswith(".v") else "z86/pc_" + os.path.basename(r); open(f"{uit}/{n}", "w").write(t); namen.append(n)
if geluid:
    from geluid_herstel import bronnen
    namen += ["z86/" + n for n in bronnen(chipset, f"{uit}/z86", True)]
b = pc_demo.rom(); open(f"{uit}/demo.hex", "w").write("".join(b[k:k + 16][::-1].hex() + "\n" for k in range(0, len(b), 16)))
q = ["", "source ddr4.qsf", "set_global_assignment -name SDC_FILE pc/pc.sdc", "set_global_assignment -name VERILOG_NON_CONSTANT_LOOP_LIMIT 100000", "set_global_assignment -name VERILOG_CONSTANT_LOOP_LIMIT 100000"]
q += ['set_global_assignment -name VERILOG_MACRO "%s"' % (m if "=" in m else m + "=1") for m in (("DOS",) + (("VRTPCI",) if vrt else ()) + (("VOODOO",) if voodoo else ()) + (("VOODOO2",) if voodoo2 else ()) + (("GELUID",) if geluid else ()) if chipset else ("PC",)) + ("Z86_HARDWARE", "Z86_L2", "Z86_HW_PATH") + (() if vol else ("Z86_PROFILE_LITE",)) + ((f"PCKLOK={round(float(klok) * 1e6)}",) if klok else ())]
# de pin van de klok heeft geen eigen weg naar een PLL, dus hij gaat via het globale kloknet
if klok: q += ["set_global_assignment -name QIP_FILE ip/pc_pll/pc_pll.qip", 'set_instance_assignment -name GLOBAL_SIGNAL "GLOBAL CLOCK" -to clk_u59', 'set_instance_assignment -name GLOBAL_SIGNAL "GLOBAL CLOCK" -to "kiesklok|uit"']; open(f"{uit}/pc/pc.sdc", "w").write("# eigen klok van de DOS-pc, los van die van de chip\nderive_pll_clocks\nset_clock_groups -asynchronous -group [get_clocks {pcklok|*outclk*}]\n# alleen de langzaamste klok wordt getoetst; de drie snellere zijn een keuze op eigen risico\nset sneller [get_clocks {pcklok|*outclk1 pcklok|*outclk2 pcklok|*outclk3}]\nset_false_path -from $sneller\nset_false_path -to $sneller\n")
if voodoo:
    sys.path.insert(0, f"{R}/fpga1768"); import proef_zsst
    os.makedirs(f"{uit}/zsst"); namen += ["zsst/" + n for n in proef_zsst.bronnen(voodoo, f"{uit}/zsst", True)]
    shutil.copy(f"{R}/pc/voodoo.sdc", f"{uit}/pc"); q += ["set_global_assignment -name SDC_FILE pc/voodoo.sdc", 'set_instance_assignment -name GLOBAL_SIGNAL "GLOBAL CLOCK" -to vd_clk']
if geluid: shutil.copy(f"{R}/pc/geluid.sdc", f"{uit}/pc"); q += ["set_global_assignment -name SDC_FILE pc/geluid.sdc", 'set_instance_assignment -name GLOBAL_SIGNAL "GLOBAL CLOCK" -to a_clk']
q += ["set_global_assignment -name SYSTEMVERILOG_FILE " + n for n in namen + (["rtl/crtc.sv"] if "vrt_host.sv" in EIGEN else []) + ["pc/" + f for f in EIGEN]]
open(f"{uit}/verite_1768.qsf", "a").write("\n".join(q) + "\n")
