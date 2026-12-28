#!/usr/bin/env python3
"""Maakt een Quartus-proefproject van een VexiiRiscv-kern (MIT, github.com/SpinalHDL/VexiiRiscv) voor de Arria 10, om klok en ruimte te meten.
Alle aansluitingen gaan via schuifregisters naar enkele pennen.  Gebruik: proef_riscv.py VexiiRiscv.v uitvoermap [periode in ns] [seed]"""
import os, re, shutil, sys


def main():
    bron, uit = sys.argv[1:3]; periode = float(sys.argv[3]) if len(sys.argv) > 3 else 8.0; seed = int(sys.argv[4]) if len(sys.argv) > 4 else 1
    os.makedirs(uit, exist_ok=True); t = open(bron).read(); shutil.copy(bron, uit + "/kern.v"); kop = t[t.index("module VexiiRiscv ("):]; kop = re.sub(r"/\*.*?\*/", "", kop[:kop.index(");")]); inn, ui = [], []
    for r, h, n in re.findall(r"(input|output)\s+(?:wire|reg)\s*(?:\[(\d+):0\])?\s*(\w+)", kop):
        if n not in ("clk", "reset"): (inn if r == "input" else ui).append((n, int(h or 0) + 1))
    def verbind(l, w):
        k, s = [], 0
        for n, b in l: k.append(".%s(%s[%d +: %d])" % (n, w, s, b)); s += b
        return k, s
    ki, ni = verbind(inn, "in_q"); ku, nu = verbind(ui, "uit_w")
    open(uit + "/proef.sv", "w").write("""module proef(input wire clk_u59, input wire d, input wire rst, output reg q);
    reg [%d:0] sch, in_q; reg [%d:0] uit_q, uit_s; reg [10:0] n; reg r1, r2; wire [%d:0] uit_w;
    always @(posedge clk_u59) begin
        r1 <= rst; r2 <= r1; n <= n + 1'b1; sch <= {sch[%d:0], d}; in_q <= sch;
        uit_q <= uit_w; uit_s <= &n ? uit_q : {1'b0, uit_s[%d:1]}; q <= uit_s[0];
    end
    VexiiRiscv kern(.clk(clk_u59), .reset(r2), %s);
endmodule
""" % (ni - 1, nu - 1, nu - 1, ni - 2, nu - 1, ", ".join(ki + ku)))
    q = ['FAMILY "Arria 10"', "DEVICE 10AXF40AA", "TOP_LEVEL_ENTITY proef", "PROJECT_OUTPUT_DIRECTORY uit", "NUM_PARALLEL_PROCESSORS 6", "SEED %d" % seed, 'OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"', "SDC_FILE proef.sdc", 'VERILOG_MACRO "SYNTHESIS=1"', "VERILOG_FILE kern.v", "SYSTEMVERILOG_FILE proef.sv"]
    open(uit + "/proef.qsf", "w").write("".join("set_global_assignment -name %s\n" % x for x in q) + 'set_location_assignment PIN_AP20 -to clk_u59\nset_instance_assignment -name IO_STANDARD "1.8 V" -to clk_u59\n')
    open(uit + "/proef.qpf", "w").write('PROJECT_REVISION = "proef"\n')
    open(uit + "/proef.sdc", "w").write("create_clock -name clk -period %s [get_ports clk_u59]\nderive_clock_uncertainty\nset_false_path -from [get_ports {d rst}]\nset_false_path -to [get_ports q]\n" % periode)


if __name__ == "__main__": main()
