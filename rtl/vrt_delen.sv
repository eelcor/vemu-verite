// vrt_delen.sv - bouwstenen van de RISC-kern: registerbestand, seed-ROM, f2i, ALU en FIFO.
// Bronnen: [S] = specificatie, [A] = aanname; zie SPEC_NOTES.md. Referentie: src/verite.c.
`default_nettype none

// %128-%255 als twee banken (even en oneven), zodat een vector in één cyclus gelezen en geschreven wordt.
module vrt_regs (
    input  wire         clk,
    input  wire  [5:0]  ra, rb,                 // rij = index[6:1]
    output wire  [31:0] a_e, a_o, b_e, b_o,
    input  wire         we_e, we_o,
    input  wire  [5:0]  wa,
    input  wire  [31:0] wd_e, wd_o
);
    // lezen tijdens schrijven van dezelfde rij hoeft niet te kloppen: de kern neemt dan de waarde uit W
    (* ramstyle = "MLAB, no_rw_check" *) reg [31:0] even [0:63];
    (* ramstyle = "MLAB, no_rw_check" *) reg [31:0] odd  [0:63];
    assign a_e = even[ra];
    assign a_o = odd[ra];
    assign b_e = even[rb];
    assign b_o = odd[rb];
    always @(posedge clk) begin
        if (we_e) even[wa] <= wd_e;
        if (we_o) odd[wa]  <= wd_o;
    end
`ifndef SYNTHESIS
    integer i;                                  // alleen voor de vergelijking; op de chip is de beginwaarde onbekend [A]
    initial for (i = 0; i < 64; i = i + 1) begin even[i] = 0; odd[i] = 0; end
`endif
endmodule

// 1/x-tabel, 8192 x 16. De inhoud is niet gedocumenteerd [A]: 2^28 / (8192 + index), afgerond.
module vrt_seedrom (
    input  wire         clk, en,
    input  wire  [12:0] a,
    output reg   [15:0] q
);
    reg [15:0] rom [0:8191];
    integer i;
    initial for (i = 0; i < 8192; i = i + 1) rom[i] = (536870912 / (8192 + i) + 1) / 2;
    always @(posedge clk) if (en) q <= rom[a];
endmodule

// float -> geheel getal: floor(f * 2^sh), verzadigd [S] 2.3a
// Rekenkundig naar rechts schuiven rondt al naar beneden af, ook onder nul. Daarom eerst het teken verwerken en dan één keer schuiven:
// de mantisse staat zeven bits naar links, en k is wat er van daaruit naar rechts moet. Dit lag eerst op het langste pad van de chip.
module vrt_f2i (
    input  wire  [31:0] f,
    input  wire  [4:0]  sh,
    output wire  [31:0] q
);
    wire signed [10:0] k = 11'sd157 - $signed({3'b0, f[30:24], f[23] | (f[30:23] == 0)}) - $signed({6'b0, sh});
    wire signed [24:0] m = ({25{f[31]}} ^ {1'b0, f[30:23] != 0, f[22:0]}) + {24'b0, f[31]};
    wire signed [31:0] w = {m, 7'b0};
    wire signed [31:0] r = w >>> (k[10:5] != 0 ? 5'd31 : k[4:0]);
    wire nan = f[30:23] == 8'hFF && f[22:0] != 0;            // [A]
    assign q = (nan || k[10]) ? {f[31] | nan, {31{!(f[31] | nan)}}} : r;
endmodule

// Alles wat in X1 klaar is. fn 0-15 = lage vier bits van de opcode; 16 en hoger: zie risc_core.
module vrt_alu (
    input  wire  [4:0]  fn,
    input  wire  [31:0] a, b,
    output reg   [31:0] r,
    output wire         groter                  // a > b met teken (clip)
);
    wire [31:0] fi;
    vrt_f2i u_f2i (.f(a), .sh(b[4:0]), .q(fi));
    assign groter = $signed(a) > $signed(b);
    wire [63:0] rot = {a, a} >> b[4:0];
    always @* case (fn)
        5'd0:  r = a + b;
        5'd1:  r = a - b;
        5'd2:  r = a & ~b;
        5'd3:  r = b - a;
        5'd4:  r = a & b;
        5'd5:  r = a | b;
        5'd6:  r = ~(a | b);
        5'd7:  r = a ^ b;
        5'd15: r = fi;
        5'd16: r = rot[31:0];
        5'd17: r = a << b[4:0];
        5'd18: r = $signed(a) >>> b[4:0];
        5'd19: r = a >> b[4:0];
        5'd20: r = {31'b0, $signed(a) < $signed(b)};
        5'd21: r = {31'b0, a < b};
        5'd22: r = {31'b0, a == b};
        5'd23: r = ($signed(a) < $signed(b)) ? a : b;
        5'd24: r = groter ? a : b;
        5'd25: r = b[31] ? -b : b;
        5'd26: r = (a + b) & 32'hFFFF0000;
        default: r = 32'b0;
    endcase
endmodule

// FIFO met de eerste twee woorden zichtbaar: één instructie mag er twee ophalen.
module vrt_fifo #(parameter LOG = 5) (
    input  wire         clk, rst,
    input  wire         push,
    input  wire  [31:0] din,
    input  wire  [1:0]  pop,
    output wire  [31:0] q0, q1,
    output reg   [LOG:0] cnt
);
    (* ramstyle = "MLAB, no_rw_check" *) reg [31:0] mem [0:(1 << LOG) - 1];
    reg [LOG-1:0] rp, wp;
    wire [LOG-1:0] rp1 = rp + 1'b1;
    assign q0 = mem[rp];
    assign q1 = mem[rp1];
    always @(posedge clk) begin
        if (push) mem[wp] <= din;
        if (rst) begin rp <= 0; wp <= 0; cnt <= 0; end
        else begin
            rp <= rp + pop;
            wp <= wp + push;
            cnt <= cnt + push - pop;
        end
    end
endmodule
`default_nettype wire
