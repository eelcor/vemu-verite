#!/usr/bin/env python3
"""Laat Quartus de PLL voor de klok van de DOS-pc maken: pc_pll.py <map met quartus> <uitvoermap/ip> <MHz>. Naast MHz komen er drie snellere klokken uit: 20/18, 20/16 en 20/15 keer zo snel, zie klokkies.sv. De gemaakte bestanden zijn van Altera: niet meeleveren."""
import os, subprocess, sys
qsys, uit, mhz = os.path.join(sys.argv[1], "..", "qsys", "bin"), os.path.abspath(sys.argv[2]), float(sys.argv[3]); os.makedirs(uit, exist_ok=True)
P = ["gui_reference_clock_frequency=100.0", "gui_use_locked=true", "gui_operation_mode=direct", "gui_number_of_clocks=4"] + ["gui_output_clock_frequency%d=%.6f" % (k, mhz * 20 / d) for k, d in enumerate((20, 18, 16, 15))]
D = ["--family=Arria 10", "--part=10AXF40AA"]
subprocess.run([os.path.join(qsys, "ip-deploy"), "--component-name=altera_iopll", "--output-name=pc_pll", *D, "--output-directory=" + uit] + ["--component-parameter=" + p for p in P], check=True)
subprocess.run([os.path.join(qsys, "qsys-generate"), os.path.join(uit, "pc_pll.ip"), "--synthesis=VERILOG", *D, "--output-directory=" + os.path.join(uit, "pc_pll")], check=True)
