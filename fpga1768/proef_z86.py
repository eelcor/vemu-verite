"""Maakt een Quartus-proefproject van z86 voor de Arria 10: kopie van de bron met Intel-geheugenaanwijzingen, plus een omhulsel dat alle
aansluitingen via schuifregisters naar enkele pennen brengt. Alleen bedoeld om klok en ruimte te meten."""
import os, re, shutil, sys
bron, uit = sys.argv[1:3]
shutil.rmtree(uit, ignore_errors=True); os.makedirs(uit)
lijst = [r for r in open(f"{bron}/rtl/files.f").read().split() if r.endswith(".sv")]
VERTAAL = {"distributed": "MLAB, no_rw_check", "block": "M20K", "ultra": "M20K"}
namen, teller = [], {}
for r in lijst:
    t = open(f"{bron}/{r}").read()
    def v(m): teller[m[2]] = teller.get(m[2], 0) + 1; return '%sstyle = "%s"' % (m[1], VERTAAL[m[2]])
    t = re.sub(r'\b(ram|rom)_style\s*=\s*"(\w+)"', v, t)
    # kleine registers die Quartus anders als (onmogelijk) geheugen ziet
    if 'l1_dcache' in r: t = re.sub(r'\(\* extract_reset = "no" \*\) logic (\[[^\]]+\])\s+(\w+)\s*\[(\w+)\];', r'logic [\3-1:0]\1 \2;', t)
    n = r.replace(".build/", "").replace("/", "_"); open(f"{uit}/{n}", "w").write(t); namen.append(n)
for f in os.listdir(f"{bron}/.build/microcode-rtl"):
    if f.endswith(".mem"): shutil.copy(f"{bron}/.build/microcode-rtl/{f}", uit)
print("geheugenaanwijzingen vertaald:", teller)
t = open(f"{bron}/rtl/z86_top.sv").read(); t = t[t.index("module z86_top"):t.index(");\n    wire [31:0] zero_gpr")]
t = re.sub(r"//.*", "", t[t.index(")\n(") + 3:])
inn, uitg = [], []
for p in t.split(","):
    m = re.match(r"\s*(input|output)\s+(?:reg|logic|wire)?\s*(\[(\d+):(\d+)\])?\s*(\w+)", p)
    assert m, p
    (inn if m[1] == "input" else uitg).append((m[5], int(m[3]) - int(m[4]) + 1 if m[2] else 1))
inn = [q for q in inn if q[0] not in ("clk", "reset_n", "memory_reset_n")]
ni, nu = sum(b for _, b in inn), sum(b for _, b in uitg)
k, i = [], 0
for n, b in inn: k.append(f".{n}(in_q[{i + b - 1}:{i}])"); i += b
i = 0
for n, b in uitg: k.append(f".{n}(uit_w[{i + b - 1}:{i}])"); i += b
open(f"{uit}/proef.sv", "w").write(f"""module proef(input wire clk_u59, input wire d, input wire rst_n, output reg q);
    reg [{ni - 1}:0] sch, in_q; reg [{nu - 1}:0] uit_q, uit_s; reg [11:0] n; reg r1, r2;
    wire [{nu - 1}:0] uit_w;
    always @(posedge clk_u59) begin
        r1 <= rst_n; r2 <= r1; n <= n + 1'b1;
        sch <= {{sch[{ni - 2}:0], d}}; in_q <= sch;
        uit_q <= uit_w; uit_s <= &n ? uit_q : {{1'b0, uit_s[{nu - 1}:1]}}; q <= uit_s[0];
    end
    z86_top #(.PROTECT_UMA_ROM(1),
`ifdef Z86_PROFILE_LITE
        .DCACHE_SET_BITS(7), .ICACHE_SET_BITS(7),
`else
        .DCACHE_SET_BITS(8), .ICACHE_SET_BITS(8),
`endif
        .ENABLE_X87(1), .CLOCK_RATE_MHZ(7'd100)) cpu (.clk(clk_u59), .reset_n(r2), .memory_reset_n(r2),
        {', '.join(k)});
endmodule
""")
print("ingangen", ni, "uitgangen", nu)
for profiel in ("lite", "full"):
    q = ['set_global_assignment -name FAMILY "Arria 10"', "set_global_assignment -name DEVICE 10AXF40AA", "set_global_assignment -name TOP_LEVEL_ENTITY proef",
         "set_global_assignment -name PROJECT_OUTPUT_DIRECTORY uit", "set_global_assignment -name NUM_PARALLEL_PROCESSORS 12",
         "set_global_assignment -name VERILOG_CONSTANT_LOOP_LIMIT 100000", "set_global_assignment -name VERILOG_NON_CONSTANT_LOOP_LIMIT 100000",
         'set_global_assignment -name OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"', "set_global_assignment -name SDC_FILE proef.sdc",
         "set_location_assignment PIN_AP20 -to clk_u59", 'set_instance_assignment -name IO_STANDARD "1.8 V" -to clk_u59']
    q += ['set_global_assignment -name VERILOG_MACRO "%s"' % m for m in ["SYNTHESIS=1", "Z86_HARDWARE=1", "Z86_L2=1", "Z86_HW_PATH=1"] + (["Z86_PROFILE_LITE=1"] if profiel == "lite" else [])]
    q += ["set_global_assignment -name SYSTEMVERILOG_FILE " + n for n in namen + ["proef.sv"]]
    open(f"{uit}/{profiel}.qsf", "w").write("\n".join(q) + "\n"); open(f"{uit}/{profiel}.qpf", "w").write(f'PROJECT_REVISION = "{profiel}"\n')
open(f"{uit}/proef.sdc", "w").write("create_clock -name clk -period 10.0 [get_ports clk_u59]\nderive_clock_uncertainty\nset_false_path -from [get_ports {d rst_n}]\nset_false_path -to [get_ports q]\n")
