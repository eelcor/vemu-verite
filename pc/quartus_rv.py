#!/usr/bin/env python3
"""Zet een Quartus-project klaar voor de 1768 met een RISC-V, de Vérité als PCI-kaart en DDR4 (macro RISCV).

Gebruik: python3 pc/quartus_rv.py VexiiRiscv.v <uitvoermap> [MHz] [seed] [voodoo2=<map zSST>] [deler=20]      de uitvoermap moet nieuw zijn; zonder MHz loopt de RISC-V op 120
Met voodoo2= staat er een Voodoo 2 naast de Vérité; zSST (Apache-2.0, github.com/nand2mario/zSST) gaat niet mee.
Zonder deler loopt de Voodoo op 50 MHz, met deler op tien keer MHz gedeeld door de deler: bij 120 is 20 60 MHz en 18 66,7 MHz. Geef pc_pll.py dan dezelfde deler.
Daarna in de uitvoermap, op een machine met Quartus Pro: ip/emif maken met ddr4_ip.py, ip/pc_pll met pc/pc_pll.py (zelfde MHz), en draai.sh.
De kern is VexiiRiscv (MIT, github.com/SpinalHDL/VexiiRiscv) en gaat niet mee; hoe hij gemaakt is staat in docs/RISCV.md.
"""
import glob, os, shutil, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); voodoo = next((x[8:] for x in sys.argv if x.startswith("voodoo2=")), None); deler = int(next((x[6:] for x in sys.argv if x.startswith("deler=")), 0)); sys.argv = [x for x in sys.argv if not x.startswith(("voodoo2=", "deler="))]
if voodoo: os.environ["VOODOO2"] = "1"                       # voor zsst_herstel.py
bron, uit = sys.argv[1:3]; mhz = float(sys.argv[3]) if len(sys.argv) > 3 else 120.0
EIGEN = ("voodoo_host.sv", "rv_brug.sv", "pc_rv.sv", "vrt_host.sv", "klokkies.sv") + (("voodoo.sv", "voodoo2_voor.sv") if voodoo else ())      # uit voodoo_host.sv alleen de rij tussen twee klokken
os.makedirs(uit); os.makedirs(uit + "/rtl"); os.makedirs(uit + "/pc"); shutil.copy(bron, uit + "/kern.v")
for f in glob.glob(R + "/rtl/*.sv"): shutil.copy(f, uit + "/rtl")
for f in EIGEN + ("pc_pll.py",): shutil.copy(R + "/pc/" + f, uit + "/pc")
for f in glob.glob(R + "/fpga1768/*.*"):
    if os.path.isfile(f): shutil.copy(f, uit)
shutil.copy(R + "/pc/draai.sh", uit); os.chmod(uit + "/draai.sh", 0o755); shutil.copy(R + "/pc/bewaakt.sh", uit)
open(uit + "/pc/pc.sdc", "w").write("""# eigen klok van de RISC-V, los van die van de chip
derive_pll_clocks
set_clock_groups -asynchronous -group [get_clocks {pcklok|*outclk*}]
# alleen de langzaamste klok wordt getoetst; de drie snellere zijn een keuze op eigen risico
set sneller [get_clocks {pcklok|*outclk1 pcklok|*outclk2 pcklok|*outclk3}]
set_false_path -from $sneller
set_false_path -to $sneller
""")
q = ["", "source ddr4.qsf", "set_global_assignment -name SDC_FILE pc/pc.sdc", "set_global_assignment -name QIP_FILE ip/pc_pll/pc_pll.qip"]
q += ['set_global_assignment -name VERILOG_MACRO "%s=%d"' % m for m in (("DOS", 1), ("VRTPCI", 1), ("RISCV", 1), ("PCKLOK", round(mhz * 1e6)))]
q += ['set_instance_assignment -name GLOBAL_SIGNAL "GLOBAL CLOCK" -to ' + n for n in ("clk_u59", '"kiesklok|uit"')]
q += ["set_global_assignment -name VERILOG_FILE kern.v", "set_global_assignment -name SYSTEMVERILOG_FILE rtl/crtc.sv"] + ["set_global_assignment -name SYSTEMVERILOG_FILE pc/" + f for f in EIGEN]
if voodoo:
    sys.path[:0] = [R + "/fpga1768", R + "/pc"]; import proef_zsst
    os.makedirs(uit + "/zsst"); namen = proef_zsst.bronnen(voodoo, uit + "/zsst", True); shutil.copy(R + "/pc/voodoo.sdc", uit + "/pc")
    k = q.index("set_global_assignment -name VERILOG_FILE kern.v"); q[k:k] = ["set_global_assignment -name SYSTEMVERILOG_FILE zsst/" + n for n in namen]
    q += ["set_global_assignment -name SDC_FILE pc/voodoo.sdc", 'set_instance_assignment -name GLOBAL_SIGNAL "GLOBAL CLOCK" -to vd_clk', 'set_global_assignment -name VERILOG_MACRO "VOODOO=1"', 'set_global_assignment -name VERILOG_MACRO "VOODOO2=1"', "set_global_assignment -name VERILOG_NON_CONSTANT_LOOP_LIMIT 100000", "set_global_assignment -name VERILOG_CONSTANT_LOOP_LIMIT 100000"]
if voodoo and deler:                                         # eigen klok uit de PLL in plaats van de halve klok
    q = [x for x in q if not x.endswith("-to vd_clk")] + ['set_global_assignment -name VERILOG_MACRO "VDKLOK=%d"' % round(mhz * 1e7 / deler)]
    s = open(uit + "/pc/voodoo.sdc").read(); k = s.index("set_clock_groups -asynchronous -group clk_vd\n"); b = s.index("create_generated_clock -name clk_vd")
    open(uit + "/pc/voodoo.sdc", "w").write("# De Voodoo heeft een eigen klok: de vijfde uitgang van de PLL.\n" + s[:b].replace("loopt op de halve klok", "loopt los") + "set_clock_groups -asynchronous -group [get_clocks {pcklok|*outclk4}]\n" + s[k:].split("\n", 1)[1])
if len(sys.argv) > 4: q.append("set_global_assignment -name SEED " + sys.argv[4])
open(uit + "/verite_1768.qsf", "a").write("\n".join(q) + "\n")
