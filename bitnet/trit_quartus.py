"""Maakt een Quartus-proefproject van heel trit (rtl/trit_kern.sv) voor de Arria 10, om klok en ruimte te meten. Niet bedoeld om te laden.
Alle aansluitingen gaan via registers en een schuifregister naar enkele pennen. De geheugens zijn leeg: de kern krijgt het model via zijn laadpoort.
Gebruik: trit_quartus.py <uitvoermap> [context, standaard 256] [periode in ns, standaard 5]     en daarna in die map: pc/draai.sh proef sta"""
import os, shutil, sys
HIER = os.path.dirname(os.path.abspath(__file__))
BRON = ("rekenrij.sv", "trit_schaal.sv", "trit_aandacht.sv", "trit_kern.sv")
# De maten van tinystories-15m.trit met 32 banen van 26 bytes, zoals "pak MODEL 32 26 maten" ze geeft.
OMHULSEL = """module proef(input wire clk_u59, input wire d, input wire rst_n, output reg q);
    localparam NU = 1 + 1 + 16 + 48 + 16 + 36 + 3;
    reg [68:0] ls; (* preserve, dont_merge, noprune *) reg [68:0] laad_q; reg [33:0] as, start_q; reg [NU-1:0] uit_q, uit_s; reg [7:0] n; reg r1, r2;
    wire [NU-1:0] uit_w;
    always @(posedge clk_u59) begin
        r1 <= !rst_n; r2 <= r1; n <= n + 1'b1;
        ls <= {ls[67:0], d}; as <= {as[32:0], ls[68]}; laad_q <= ls; start_q <= as;
        uit_q <= uit_w; uit_s <= &n ? uit_q : {1'b0, uit_s[NU-1:1]}; q <= uit_s[0];
    end
    trit_kern #(.P(32), .BYTES(26), .KOPPEN(6), .LAGEN(8), .CTX(%d), .VOCAB(4096), .FFN(1536), .WDIEP(3411), .GDIEP(673)) k(.clk(clk_u59), .rst(r2),
        .l_we(laad_q[68]), .l_vak(laad_q[67:64]), .l_rij(laad_q[63:48]), .l_deel(laad_q[47:40]), .l_d(laad_q[39:0]),
        .start(start_q[33]), .wil_uit(start_q[32]), .token(start_q[31:16]), .plaats(start_q[15:0]),
        .bezig(uit_w[0]), .uit_v(uit_w[1]), .uit_i(uit_w[17:2]), .uit_l(uit_w[65:18]), .beste(uit_w[81:66]), .uit_schaal(uit_w[117:82]), .fout(uit_w[120:118]));
endmodule
"""
SDC = """create_clock -name clk -period %s [get_ports clk_u59]
derive_clock_uncertainty
set_false_path -from [get_ports {d rst_n}]
set_false_path -to [get_ports q]
# Laden mag langzaam: wie laadt houdt adres en gegevens rond l_we minstens vier klokslagen vast.
set_multicycle_path -setup 4 -from [get_registers {laad_q[*]}]
set_multicycle_path -hold 3 -from [get_registers {laad_q[*]}]
"""


def maak(uit, ctx, periode):
    os.makedirs(uit)                                        # bestaat hij al, dan stopt het hier
    for f in BRON: shutil.copy(f"{HIER}/rtl/{f}", uit)
    open(f"{uit}/proef.sv", "w").write(OMHULSEL % ctx)
    g = "set_global_assignment -name "
    q = [g + 'FAMILY "Arria 10"', g + "DEVICE 10AXF40AA", g + "TOP_LEVEL_ENTITY proef", g + "PROJECT_OUTPUT_DIRECTORY uit", g + "NUM_PARALLEL_PROCESSORS 12",
         g + 'OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"', g + "SDC_FILE proef.sdc"] + [g + "SYSTEMVERILOG_FILE " + f for f in BRON + ("proef.sv",)] + [
         "set_location_assignment PIN_AP20 -to clk_u59", 'set_instance_assignment -name IO_STANDARD "1.8 V" -to clk_u59']
    open(f"{uit}/proef.qsf", "w").write("\n".join(q) + "\n"); open(f"{uit}/proef.qpf", "w").write('PROJECT_REVISION = "proef"\n')
    open(f"{uit}/proef.sdc", "w").write(SDC % periode)


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a: sys.exit(__doc__)
    maak(a[0], int(a[1]) if len(a) > 1 else 256, float(a[2]) if len(a) > 2 else 5.0)
