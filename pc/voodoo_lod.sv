// Het textuurniveau (LOD) van de Voodoo per beeldpunt, na de deling van zSST (tmu/sst1_tmu_front_staged.sv). Zie ronde 49 in SPEC_NOTES.md.
//
// De chip krijgt de hellingen van S/W, T/W en 1/W. De echte verandering van S per punt is (d(S/W) - S x d(1/W)) x W. Zonder dat tweede deel groeit het niveau met de
// afstand van S en T tot nul, en worden vloeren dichtbij vaag. Niveau = log2(grootste verandering) + bijstelling, tussen de grenzen uit tLOD. 86Box rekent ook zo [B];
// of de echte Voodoo 1 het deed is niet bekend [A].
//
// in (tegelijk met start van de deling): de hellingen. Vier klokken later (door): S en T in 14.4 zonder overloop, en -log2(1/W) in 8.8. Vier klokken daarna: klaar met lod.
`timescale 1ns/1ps
module voodoo_lod (
    input  wire clk, reset_n,
    input  wire signed [31:0] dsdx, dtdx, dsdy, dtdy, dwdx, dwdy,       // S en T 14.18, 1/W 2.30
    input  wire door, input wire signed [23:0] s, t, input wire signed [15:0] diepte, input wire [1:0] rooster,
    input  wire [31:0] mode, tlod,
    output reg klaar, output reg [11:0] lod, output reg [3:0] laag, output reg vergroot);
    import sst1_tmu_tables_pkg::*;
    // de hellingen lopen vier klokken mee met de deling
    reg [191:0] h0, h1, h2, h3;
    always @(posedge clk) begin h0 <= {dsdx, dtdx, dsdy, dtdy, dwdx, dwdy}; h1 <= h0; h2 <= h1; h3 <= h2; end
    wire signed [31:0] sx = h3[191:160], tx = h3[159:128], sy = h3[127:96], ty = h3[95:64], wx = h3[63:32], wy = h3[31:0];
    function automatic signed [31:0] echt(input signed [31:0] h, input signed [23:0] c, input signed [31:0] w, input persp);
        logic signed [55:0] p, v;                                       // 14.4 x 2.30 = 34 cijfers achter de komma, terug naar 18
        p = c * w; v = 56'(h) - (persp ? p >>> 16 : 56'sd0);
        return v > 56'sh7FFFFFFF ? 32'sh7FFFFFFF : v < -56'sh7FFFFFFF ? -32'sh7FFFFFFF : v[31:0];
    endfunction
    // 1: de echte hellingen (nog x 1/W)
    reg v1, v2, v3; reg signed [31:0] ex, fx, ey, fy; reg signed [15:0] d1, d2, d3; reg [1:0] r1, r2, r3;
    // 2: kwadraten; 3: log2 van de wortel van de grootste som
    reg [63:0] kex, kfx, key, kfy; reg signed [15:0] basis;
    logic [63:0] gx, gy, g, n; logic [6:0] hoog;
    always_comb begin
        gx = kex + kfx; gy = key + kfy; g = gx > gy ? gx : gy; hoog = 0; for (int i = 0; i < 64; i++) if (g[i]) hoog = i[6:0]; n = g << (63 - hoog); end
    // 4: bijstellen en begrenzen
    logic signed [15:0] ruw, w, laagst, hoogst;
    always_comb begin
        ruw = basis + d3 + (16'($signed(tlod[17:12])) <<< 6); w = mode[4] ? ruw + $signed({8'd0, r3, 6'd0}) : ruw;
        laagst = $signed({4'd0, tlod[5:0], 6'd0}); hoogst = $signed({4'd0, tlod[11:6], 6'd0}); if (hoogst > 16'sh0800) hoogst = 16'sh0800;
        w = w < laagst ? laagst : w > hoogst ? hoogst : w; end
    always @(posedge clk) begin
        ex <= echt(sx, s, wx, mode[0]); fx <= echt(tx, t, wx, mode[0]); ey <= echt(sy, s, wy, mode[0]); fy <= echt(ty, t, wy, mode[0]); d1 <= diepte; r1 <= rooster;
        kex <= ex * ex; kfx <= fx * fx; key <= ey * ey; kfy <= fy * fy; d2 <= d1; r2 <= r1;
        basis <= g == 0 ? -16'sd8192 : ($signed({1'b0, hoog, 8'd0}) + $signed({8'd0, sst1_log_fraction(n[62:55])}) - 16'sd9216) >>> 1; d3 <= d2; r3 <= r2;
        vergroot <= ruw < laagst; lod <= tlod[23] ? {w[11:8], 8'd0} : w[11:0]; laag <= w[11:8] > 4'd8 ? 4'd8 : w[11:8];
        {klaar, v3, v2, v1} <= reset_n ? {v3, v2, v1, door} : 4'd0;
    end
endmodule
