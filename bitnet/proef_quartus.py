"""Maakt een Quartus-proefproject van de ternaire rekenrij voor de Arria 10, om klok en ruimte te meten. Niet bedoeld om te laden.
Alle aansluitingen gaan via registers en een schuifregister naar enkele pennen; die registers tellen niet mee in de regel van rekenrij:r.
Gebruik: proef_quartus.py <uitvoermap> [BANEN] [BYTES] [periode in ns]     en daarna in die map: quartus_syn proef, quartus_fit proef, quartus_sta proef"""
import os, shutil, sys
HIER = os.path.dirname(os.path.abspath(__file__))
OMHULSEL = """module proef(input wire clk_u59, input wire d, input wire rst_n, output reg q);
    localparam BANEN = %d, BYTES = %d, MAXKOL = 1536, MAXRIJ = 1536, L = 5 * BYTES, GR = (MAXKOL + L - 1) / L,
        AG = GR > 1 ? $clog2(GR) : 1, BK = $clog2(MAXKOL + 1), BR = $clog2(MAXRIJ + 1), SB = $clog2(MAXKOL * 128 + 1) + 1,
        NI = 6 + AG + 8*L + BR + BK + 8*BYTES*BANEN, NU = 7 + SB*BANEN + BANEN + BR;
    reg [NI-1:0] sch, in_q; reg [NU-1:0] uit_q, uit_s; reg [12:0] n; reg r1, r2;
    wire [NU-1:0] uit_w;
    always @(posedge clk_u59) begin
        r1 <= !rst_n; r2 <= r1; n <= n + 1'b1;
        sch <= {sch[NI-2:0], d}; in_q <= sch;
        uit_q <= uit_w; uit_s <= &n ? uit_q : {1'b0, uit_s[NU-1:1]}; q <= uit_s[0];
    end
    wire x_we, x_bank, start, start_bank, gew_geldig, uit_klaar; wire [AG-1:0] x_adr; wire [8*L-1:0] x_data;
    wire [BR-1:0] start_rij, uit_rij; wire [BK-1:0] start_kol; wire [8*BYTES*BANEN-1:0] gew;
    wire [1:0] x_bezig; wire start_klaar, maat_fout, gew_klaar, uit_geldig, uit_laatste, uit_fout; wire [SB*BANEN-1:0] uit_som; wire [BANEN-1:0] uit_masker;
    assign {x_we, x_bank, start, start_bank, gew_geldig, uit_klaar, x_adr, x_data, start_rij, start_kol, gew} = in_q;
    assign uit_w = {x_bezig, start_klaar, maat_fout, gew_klaar, uit_geldig, uit_laatste ^ uit_fout, uit_som, uit_masker, uit_rij};
    rekenrij #(.BANEN(BANEN), .BYTES(BYTES), .MAXKOL(MAXKOL), .MAXRIJ(MAXRIJ)) r(.clk(clk_u59), .rst(r2), .*);
endmodule
"""
def maak(uit, banen, byt, periode):
    os.makedirs(uit)                                        # bestaat hij al, dan stopt het hier
    shutil.copy(f"{HIER}/rtl/rekenrij.sv", uit); open(f"{uit}/proef.sv", "w").write(OMHULSEL % (banen, byt))
    g = "set_global_assignment -name "
    q = [g + 'FAMILY "Arria 10"', g + "DEVICE 10AXF40AA", g + "TOP_LEVEL_ENTITY proef", g + "PROJECT_OUTPUT_DIRECTORY uit", g + "NUM_PARALLEL_PROCESSORS 12",
         g + 'OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"', g + "SDC_FILE proef.sdc", g + "SYSTEMVERILOG_FILE rekenrij.sv", g + "SYSTEMVERILOG_FILE proef.sv",
         "set_location_assignment PIN_AP20 -to clk_u59", 'set_instance_assignment -name IO_STANDARD "1.8 V" -to clk_u59']
    open(f"{uit}/proef.qsf", "w").write("\n".join(q) + "\n"); open(f"{uit}/proef.qpf", "w").write('PROJECT_REVISION = "proef"\n')
    open(f"{uit}/proef.sdc", "w").write(f"create_clock -name clk -period {periode} [get_ports clk_u59]\nderive_clock_uncertainty\n"
        "set_false_path -from [get_ports {d rst_n}]\nset_false_path -to [get_ports q]\n")
if __name__ == "__main__":
    a = sys.argv[1:]
    if not a: sys.exit(__doc__)
    maak(a[0], int(a[1]) if len(a) > 1 else 32, int(a[2]) if len(a) > 2 else 26, float(a[3]) if len(a) > 3 else 5.0)
