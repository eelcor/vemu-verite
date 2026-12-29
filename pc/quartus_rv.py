#!/usr/bin/env python3
"""Zet een Quartus-project klaar voor de 1768 met een RISC-V, de Vérité als PCI-kaart en DDR4 (macro RISCV).

Gebruik: python3 pc/quartus_rv.py VexiiRiscv.v <uitvoermap> [MHz] [seed]        de uitvoermap moet nieuw zijn; zonder MHz loopt de RISC-V op 120
Daarna in de uitvoermap, op een machine met Quartus Pro: ip/emif maken met ddr4_ip.py, ip/pc_pll met pc/pc_pll.py (zelfde MHz), en draai.sh.
De kern is VexiiRiscv (MIT, github.com/SpinalHDL/VexiiRiscv) en gaat niet mee; hoe hij gemaakt is staat in docs/RISCV.md.
"""
import glob, os, shutil, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); bron, uit = sys.argv[1:3]; mhz = float(sys.argv[3]) if len(sys.argv) > 3 else 120.0
EIGEN = ("voodoo_host.sv", "rv_brug.sv", "pc_rv.sv", "vrt_host.sv", "klokkies.sv")      # uit voodoo_host.sv alleen de rij tussen twee klokken
os.makedirs(uit); os.makedirs(uit + "/rtl"); os.makedirs(uit + "/pc"); shutil.copy(bron, uit + "/kern.v")
for f in glob.glob(R + "/rtl/*.sv"): shutil.copy(f, uit + "/rtl")
for f in EIGEN + ("pc_pll.py",): shutil.copy(R + "/pc/" + f, uit + "/pc")
for f in glob.glob(R + "/fpga1768/*.*"):
    if os.path.isfile(f): shutil.copy(f, uit)
shutil.copy(R + "/pc/draai.sh", uit); os.chmod(uit + "/draai.sh", 0o755)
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
if len(sys.argv) > 4: q.append("set_global_assignment -name SEED " + sys.argv[4])
open(uit + "/verite_1768.qsf", "a").write("\n".join(q) + "\n")
