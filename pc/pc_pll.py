#!/usr/bin/env python3
"""Laat Quartus de PLL voor de klok van de DOS-pc maken: pc_pll.py <map met quartus> <uitvoermap/ip> <MHz> [deler]. Met een deler komt er een vijfde klok bij voor de Voodoo 2: tien keer MHz gedeeld door de deler. Naast MHz komen er drie snellere klokken uit: 20/18, 20/16 en 20/15 keer zo snel, of boven de 80 MHz 10/9, 10/8 en 10/7, zie klokkies.sv. De gemaakte bestanden zijn van Altera: niet meeleveren."""
import os, subprocess, sys
qsys, uit, mhz = os.path.join(sys.argv[1], "..", "qsys", "bin"), os.path.abspath(sys.argv[2]), float(sys.argv[3]); os.makedirs(uit, exist_ok=True)
D4 = (20, 18, 16, 15) if mhz <= 80 else (10, 9, 8, 7)          # de PLL zelf loopt op 600 tot 1600 MHz
vd = int(sys.argv[4]) if len(sys.argv) > 4 else 0; assert not vd or mhz > 80
P = ["gui_reference_clock_frequency=100.0", "gui_use_locked=true", "gui_operation_mode=direct", "gui_number_of_clocks=%d" % (4 + (vd > 0))] + ["gui_output_clock_frequency%d=%.6f" % (k, mhz * D4[0] / d) for k, d in enumerate(D4 + ((vd,) if vd else ()))]
D = ["--family=Arria 10", "--part=10AXF40AA"]
subprocess.run([os.path.join(qsys, "ip-deploy"), "--component-name=altera_iopll", "--output-name=pc_pll", *D, "--output-directory=" + uit] + ["--component-parameter=" + p for p in P], check=True)
subprocess.run([os.path.join(qsys, "qsys-generate"), os.path.join(uit, "pc_pll.ip"), "--synthesis=VERILOG", *D, "--output-directory=" + os.path.join(uit, "pc_pll")], check=True)
