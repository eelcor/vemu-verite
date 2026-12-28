// Toets voor de keuze van het textuurniveau: de deling van zSST (hersteld) met pc/voodoo_lod.sv erachter. Leest punten uit +in, stuurt ze elke klok achter elkaar en drukt
// per punt het niveau af (4.8): LOD van voodoo_lod, OUD zoals zSST het zelf berekent. Zie tests/voodoo_test.py en ronde 49.
`timescale 1ns/1ps
module tb_voodoo_lod;
    logic clk = 0, rst_n = 0, start = 0; always #5 clk = !clk;
    logic signed [31:0] sx, tx, sy, ty, wx, wy; logic signed [63:0] s, t, q; logic [31:0] tlod, mode; wire done, klaar, vergroot, nul; wire [11:0] lod, oud; wire [3:0] laag; integer f, n, i; reg [8*256-1:0] naam;
    wire signed [23:0] sw, tw; wire signed [15:0] diepte; wire [1:0] rooster;
    sst1_tmu_front_staged dut (.clk(clk), .reset_n(rst_n), .start(start), .pixel_x(10'd0), .pixel_y(10'd0), .s_over_w(s), .t_over_w(t), .one_over_w(q),
        .dsdx(sx), .dtdx(tx), .dsdy(sy), .dtdy(ty), .texture_mode(mode), .tlod(tlod), .busy(), .done(done), .tex_s(), .tex_t(), .lod(oud), .lod_level(), .magnification(), .clamp_to_zero(nul),
        .tex_sw(sw), .tex_tw(tw), .diepte(diepte), .rooster(rooster));
    logic [31:0] mo [0:7], tl [0:7];                   // stand en grenzen lopen hier mee; in de chip staan ze per driehoek vast
    voodoo_lod niveau (.clk, .reset_n(rst_n), .dsdx(sx), .dtdx(tx), .dsdy(sy), .dtdy(ty), .dwdx(wx), .dwdy(wy), .door(done), .s(sw), .t(tw), .diepte(diepte), .rooster(rooster),
        .mode(mo[3]), .tlod(tl[6]), .klaar(klaar), .lod(lod), .laag(laag), .vergroot(vergroot));
    always @(posedge clk) begin mo[0] <= mode; tl[0] <= tlod; for (i = 1; i < 8; i++) begin mo[i] <= mo[i-1]; tl[i] <= tl[i-1]; end end
    always @(negedge clk) begin if (done) $display("OUD %0d", oud); if (klaar) $display("LOD %0d", lod); end
    initial begin
        if (!$value$plusargs("in=%s", naam)) $finish; f = $fopen(naam, "r"); repeat (4) @(posedge clk); rst_n <= 1; repeat (2) @(posedge clk);
        forever begin
            @(negedge clk) n = $fscanf(f, "%d %d %d %d %d %d %d %d %d %h %h", s, t, q, sx, tx, sy, ty, wx, wy, mode, tlod); start = n == 11;
            if (n != 11) begin repeat (20) @(negedge clk); $finish; end
        end
    end
endmodule
