#!/usr/bin/env python3
"""Zet het Quartus-project van het meetontwerp (bitnet/rtl/meting_1768.sv) klaar: meting_quartus.py <map met quartus> <uitvoermap> [--zonder-ip]

Laat Quartus de DDR4-regelaar (fpga1768/ddr4_ip.py) en een PLL van 200 MHz maken. Quartus blijft daarbij soms hangen, dus draai dit met
de bewaking eromheen (pc/bewaakt.sh ip.log python3 bitnet/meting_quartus.py ...); opnieuw beginnen in dezelfde map mag. Daarna in de uitvoermap: pc/draai.sh meting. Wat Quartus maakt is van Altera: niet meeleveren. Dit programma laadt niets op de kaart."""
import os, re, shutil, subprocess, sys
HIER = os.path.dirname(os.path.abspath(__file__)); BORD = os.path.join(HIER, "..", "fpga1768")
SDC = """create_clock -name clk_u59 -period 10.0 [get_ports clk_u59]
create_clock -name tck -period 33.3 [get_ports altera_reserved_tck]
derive_pll_clocks
derive_clock_uncertainty
# De 200 MHz, de twee klokken van de regelaars en die van de kabel staan los van elkaar. Tellers gaan in Gray-code over; opdrachten staan stil tot het antwoord er is.
set_clock_groups -asynchronous -group [get_clocks {*pll*}] -group [get_clocks tck] -group [get_clocks {*k1|ddr*}] -group [get_clocks {*k2|ddr*}]
set_false_path -to [get_ports {leds[*]}]
foreach k {k1 k2} { foreach t {wg rg} {
    set_max_skew -from [get_registers "$k|lz|rij|$t\\[*\\]"] -to [get_registers "$k|lz|rij|${t}1\\[*\\]"] 3.0
    set_net_delay -max 3.0 -from [get_registers "$k|lz|rij|$t\\[*\\]"] -to [get_registers "$k|lz|rij|${t}1\\[*\\]"]
} }
"""


def main():
    a = [x for x in sys.argv[1:] if x != "--zonder-ip"]
    if len(a) != 2: sys.exit(__doc__)
    quartus, uit = a[0], os.path.abspath(a[1]); os.makedirs(uit, exist_ok=True)
    if not os.path.exists(uit + "/meting.qpf") and set(os.listdir(uit)) - {"ip.log", "stand.txt", "hartslag", "draai.txt"}: sys.exit("die map is al in gebruik")
    for f in (HIER + "/rtl/langlezer.sv", HIER + "/rtl/meting_1768.sv", BORD + "/jtag_brug.sv"): shutil.copy(f, uit)
    g = "set_global_assignment -name "; q = []
    for r in open(BORD + "/verite_1768.qsf"):                                  # chip, klok- en ledpennen; niet de bronnen van de Verite
        if not re.search(r"SYSTEMVERILOG_FILE|SDC_FILE|TOP_LEVEL_ENTITY|SEED", r): q.append(r.rstrip())
    for r in open(BORD + "/ddr4.qsf"):                                         # de pennen van beide kanalen
        if not re.search(r"SYSTEMVERILOG_FILE|SDC_FILE|VERILOG_MACRO", r): q.append(r.rstrip())
    q += [g + "TOP_LEVEL_ENTITY meting_1768", g + "QIP_FILE ip/meet_pll/meet_pll.qip", g + "SDC_FILE meting.sdc"] + [g + "SYSTEMVERILOG_FILE " + f for f in ("jtag_brug.sv", "langlezer.sv", "meting_1768.sv")]
    q.append("set_instance_assignment -name GLOBAL_SIGNAL GLOBAL_CLOCK -to clk_u59")     # de klokpen heeft geen eigen baan naar een PLL
    open(uit + "/meting.qsf", "w").write("\n".join(q) + "\n"); open(uit + "/meting.qpf", "w").write('PROJECT_REVISION = "meting"\n'); open(uit + "/meting.sdc", "w").write(SDC)
    if "--zonder-ip" in sys.argv: return
    # Wat al af is blijft staan: na een vastloper hoeft alleen het laatste stuk opnieuw.
    if not os.path.exists(uit + "/ip/regelaar_klaar"):
        subprocess.run([sys.executable, BORD + "/ddr4_ip.py", quartus, uit + "/ip"], check=True); open(uit + "/ip/regelaar_klaar", "w").close()
    if os.path.exists(uit + "/ip/pll_klaar"): return
    qsys, d = os.path.join(quartus, "..", "qsys", "bin"), ["--family=Arria 10", "--part=10AXF40AA"]
    p = ["gui_reference_clock_frequency=100.0", "gui_use_locked=true", "gui_operation_mode=direct", "gui_number_of_clocks=1", "gui_output_clock_frequency0=200.0"]
    subprocess.run([os.path.join(qsys, "ip-deploy"), "--component-name=altera_iopll", "--output-name=meet_pll", *d, "--output-directory=" + uit + "/ip"] + ["--component-parameter=" + x for x in p], check=True)
    subprocess.run([os.path.join(qsys, "qsys-generate"), uit + "/ip/meet_pll.ip", "--synthesis=VERILOG", *d, "--output-directory=" + uit + "/ip/meet_pll"], check=True); open(uit + "/ip/pll_klaar", "w").close()


if __name__ == "__main__": main()
