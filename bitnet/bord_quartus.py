#!/usr/bin/env python3
"""Zet het Quartus-project klaar van het bordontwerp van trit (rtl/trit_1768.sv):  bord_quartus.py <map met quartus> <uitvoermap> <MHz> [context, standaard 256] [seed, standaard 1]

Laat Quartus de PLL maken. Hij blijft daarbij soms hangen, dus draai dit met de bewaking eromheen (pc/bewaakt.sh ip.log python3 ...); opnieuw in dezelfde map mag.
Daarna in de uitvoermap: pc/draai.sh trit. Wat Quartus maakt is van Altera: niet meeleveren. Dit programma laadt niets op de kaart."""
import os, re, shutil, subprocess, sys
HIER = os.path.dirname(os.path.abspath(__file__)); BORD = os.path.join(HIER, "..", "fpga1768")
BRON = [HIER + "/rtl/" + f for f in ("rekenrij.sv", "trit_schaal.sv", "trit_aandacht.sv", "trit_kern.sv", "trit_1768.sv")] + [BORD + "/jtag_brug.sv"]
SDC = """create_clock -name clk_u59 -period 10.0 [get_ports clk_u59]
create_clock -name tck -period 33.3 [get_ports altera_reserved_tck]
derive_pll_clocks
derive_clock_uncertainty
set_clock_groups -asynchronous -group [get_clocks {*pll*}] -group [get_clocks tck] -group [get_clocks clk_u59]
set_false_path -to [get_ports {leds[*]}]
# Laden mag langzaam: adres en gegevens staan ruim voor en na het schrijfsein stil, en dat duurt acht klokslagen.
set_multicycle_path -setup 4 -from [get_registers {laad_q[*]}]
set_multicycle_path -hold 3 -from [get_registers {laad_q[*]}]
"""


def main():
    a = sys.argv[1:]
    if len(a) < 3: sys.exit(__doc__)
    quartus, uit, mhz, ctx, seed = a[0], os.path.abspath(a[1]), float(a[2]), int(a[3]) if len(a) > 3 else 256, int(a[4]) if len(a) > 4 else 1; os.makedirs(uit, exist_ok=True)
    if not os.path.exists(uit + "/trit.qpf") and set(os.listdir(uit)) - {"ip.log", "stand.txt", "hartslag", "draai.txt"}: sys.exit("die map is al in gebruik")
    for f in BRON: shutil.copy(f, uit)
    g = "set_global_assignment -name "
    q = [r.rstrip() for r in open(BORD + "/verite_1768.qsf") if not re.search(r"SYSTEMVERILOG_FILE|SDC_FILE|TOP_LEVEL_ENTITY|SEED", r)]     # chip, klok- en ledpennen
    q += [g + "TOP_LEVEL_ENTITY trit_1768", g + "SEED %d" % seed, g + "QIP_FILE ip/trit_pll/trit_pll.qip", g + "SDC_FILE trit.sdc", "set_parameter -name CTX %d" % ctx, "set_parameter -name KHZ %d" % round(mhz * 1000)]
    q += [g + "SYSTEMVERILOG_FILE " + os.path.basename(f) for f in BRON] + ["set_instance_assignment -name GLOBAL_SIGNAL GLOBAL_CLOCK -to clk_u59"]        # de klokpen heeft geen eigen baan naar een PLL
    open(uit + "/trit.qsf", "w").write("\n".join(q) + "\n"); open(uit + "/trit.qpf", "w").write('PROJECT_REVISION = "trit"\n'); open(uit + "/trit.sdc", "w").write(SDC)
    if os.path.exists(uit + "/ip/pll_klaar"): return
    qsys, d = os.path.join(quartus, "..", "qsys", "bin"), ["--family=Arria 10", "--part=10AXF40AA"]
    p = ["gui_reference_clock_frequency=100.0", "gui_use_locked=true", "gui_operation_mode=direct", "gui_number_of_clocks=1", "gui_output_clock_frequency0=%.6f" % mhz]
    subprocess.run([os.path.join(qsys, "ip-deploy"), "--component-name=altera_iopll", "--output-name=trit_pll", *d, "--output-directory=" + uit + "/ip"] + ["--component-parameter=" + x for x in p], check=True)
    subprocess.run([os.path.join(qsys, "qsys-generate"), uit + "/ip/trit_pll.ip", "--synthesis=VERILOG", *d, "--output-directory=" + uit + "/ip/trit_pll"], check=True); open(uit + "/ip/pll_klaar", "w").close()


if __name__ == "__main__": main()
