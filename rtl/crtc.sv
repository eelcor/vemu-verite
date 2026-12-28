// crtc.sv - beeldregisters en kleurentabel van de Vérité, voor de host en voor de RISC, met een beeldstraal zonder beelduitvoer.
//
// Host: 0x80-0x9C (CRTC [S] 5.14) en 0xB0-0xBF (kleurentabel [S] 7, per byte). RISC: 0xFFE00400 en verder, om de 32 bytes, en 0xFFE00580 en verder,
// om de 8 bytes. Gedrag als in vemu: CRTCHorz gaat in bij het schrijven van CRTCVert, FrameBaseB bij FrameBaseA; FrameBaseA wist FrameSwitched
// (behalve tijdens de onderdrukking) en FrameDisplayed.
// Met BEELD > 0 loopt de beeldstraal: BEELD cycli per beeld, wat er ook in de registers staat [A]. Aan het eind van de laatste beeldlijn wacht hij zolang
// stop hoog is; dan leest iemand het beeld nog. Tijdens de onderdrukking volgt zicht FrameBaseA. Met BEELD = 0 geeft vsync van buiten de beeldwissel aan.
`default_nettype none
module vrt_crtc #(parameter integer BEELD = 0) (
    input  wire         clk, rst,
    input  wire         h_v, h_we,              // host, één cyclus; gaat voor
    input  wire  [5:2]  h_a,                    // adres - 0x80
    input  wire  [3:0]  h_be,
    input  wire  [31:0] h_wd,
    output reg   [31:0] h_q,                    // hangt alleen van h_a en h_be af
    input  wire         x_req, x_we,            // RISC, zie verite_chip.sv
    input  wire  [9:3]  x_a,
    input  wire  [31:0] x_wd,
    output wire         x_ack,
    output reg   [31:0] x_q,
    input  wire         vsync, stop,
    output reg          wissel,                 // puls: begin van de onderdrukking
    output reg   [31:0] zicht,                  // het beeld dat nu te zien is
    output reg   [15:0] stap,                   // regelafstand in bytes, uit CRTCOffset
    output wire  [10:0] breed, hoog,
    output wire  [3:0]  fmt,
    output reg   [7:0]  beeld_n
);
    reg  [31:0] test, ctl, horz, horz_s, vert, fbb, fbb_s, fba, offs, status;
    reg         verw, getoond;                               // FrameSwitched en FrameDisplayed
    reg  [1:0]  deel;                                        // CRTCStatus 23:22: 0 beeld, 1 voor, 3 sync, 2 na
    reg  [10:0] over;
    assign x_ack = x_req && !h_v;
    wire [31:0] ctl_r = (ctl & ~32'h44000) | {13'd0, verw, 3'd0, getoond, 14'd0};

    // ------------------------------------------------------------ één schrijfpoort: host of RISC
    wire        x_crtc = x_a[9:8] == 2'b00, x_dac = x_a[9:7] == 3'b011;
    wire        w = h_v ? h_we : x_req && x_we;
    wire        w_crtc = w && (h_v ? !h_a[5] : x_crtc), w_dac = w && (h_v ? &h_a[5:4] : x_dac);
    wire [2:0]  n = h_v ? h_a[4:2] : x_a[7:5];
    wire [3:0]  be = h_v ? h_be : 4'hF;
    wire [31:0] d = h_v ? h_wd : x_wd;
    wire [31:0] m = {{8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};
    wire        w_fba = w_crtc && n == 3'd5;
    wire [1:0]  hb = h_be[0] ? 2'd0 : h_be[1] ? 2'd1 : h_be[2] ? 2'd2 : 2'd3;       // de laagste byte telt
    wire [3:0]  dn = h_v ? {h_a[3:2], hb} : x_a[6:3];
    wire [7:0]  dd = h_v ? h_wd[8 * hb +: 8] : x_wd[7:0];
    always @(posedge clk) begin
        if (w_crtc) case (n)
            3'd0: test <= (test & ~m) | (d & m);
            3'd1: ctl <= (ctl & ~m) | (d & m);
            3'd2: horz_s <= (horz_s & ~m) | (d & m);
            3'd3: begin vert <= (vert & ~m) | (d & m); horz <= horz_s; end
            3'd4: fbb_s <= (fbb_s & ~m) | (d & m);
            3'd5: begin fba <= (fba & ~m) | (d & m); fbb <= fbb_s; end
            3'd6: offs <= (offs & ~m) | (d & m);
            default: ;                                       // CRTCStatus: alleen lezen
        endcase
        if (rst) begin test <= 0; ctl <= 0; horz <= 0; horz_s <= 0; vert <= 0; fbb <= 0; fbb_s <= 0; fba <= 0; offs <= 0; end
    end

    // ------------------------------------------------------------ kleurentabel: rood, groen, blauw na elkaar. Alleen opslag [A]
    (* ramstyle = "M20K, no_rw_check" *) reg [7:0] palet [0:1023];
    reg  [7:0]  dac [0:15];
    reg  [9:0]  wi, ri;                                      // {kleur, onderdeel}
    reg  [7:0]  pq;
    function [9:0] verder(input [9:0] i); verder = i[1] ? {i[9:2] + 8'd1, 2'd0} : i + 10'd1; endfunction
    wire        r_dac = dn == 4'd1 && (h_v ? !h_we && &h_a[5:4] : x_req && !x_we && x_dac);
    always @(posedge clk) begin
        pq <= palet[ri];
        if (w_dac) begin
            dac[dn] <= dd;
            if (dn == 4'd0) wi <= {dd, 2'd0};
            if (dn == 4'd3) ri <= {dd, 2'd0};
            if (dn == 4'd1) begin palet[wi] <= dd; wi <= verder(wi); end
        end else if (r_dac) ri <= verder(ri);
        if (rst) begin wi <= 0; ri <= 0; end
    end

    // ------------------------------------------------------------ lezen
    // in één vector, zodat een simulator elke verandering ziet. [A] bit 16 van CRTCTest kijkt alleen naar de verticale onderdrukking
    wire [255:0] lees = {status, offs, fba, fbb, vert, horz, ctl_r, {13'd0, deel != 0, 1'b0, deel != 0, test[15:0]}};
    wire [127:0] dac_a = {dac[15], dac[14], dac[13], dac[12], dac[11], dac[10], dac[9], dac[8], dac[7], dac[6], dac[5], dac[4], dac[3], dac[2], pq, dac[0]};
    always @* begin
        h_q = !h_a[5] ? lees[32 * h_a[4:2] +: 32] : &h_a[5:4] ? dac_a[32 * h_a[3:2] +: 32] : 32'd0;
        x_q = x_crtc ? lees[32 * x_a[7:5] +: 32] : x_dac ? {24'd0, dac_a[8 * x_a[6:3] +: 8]} : 32'd0;
    end

    // ------------------------------------------------------------ beeldstraal
    wire [6:0]  l_na = {1'b0, vert[16:11]}, l_voor = {1'b0, vert[25:20]};
    reg  [11:0] lijnen;
    reg  [8:0]  tekens;                                      // breedte van een lijn in stukken van 8 punten
    reg  [31:0] acc, hacc;
    reg  [20:0] tempo;
    reg  [8:0]  hx;
    wire        lijn = BEELD != 0 && acc >= BEELD;
    wire        klaar = lijn && over == 0;
    wire        begint = BEELD == 0 ? vsync : klaar && deel == 2'd0 && !stop;
    always @(posedge clk) begin
        lijnen <= {1'b0, vert[10:0]} + {5'd0, l_na} + {9'd0, vert[19:17]} + {5'd0, l_voor} + 12'd4;
        tekens <= {1'b0, horz[7:0]} + {3'd0, horz[14:9]} + {4'd0, horz[20:16]} + {6'd0, horz[23:21]} + 9'd4;
        tempo <= lijnen * tekens;
        wissel <= begint;
        if (BEELD != 0) begin
            if (lijn && klaar && deel == 2'd0 && stop) begin end          // het beeld wordt nog gelezen
            else begin
                acc <= acc + {20'd0, lijnen} - (lijn ? BEELD : 0);
                if (lijn) begin hacc <= 0; hx <= 0; end
                else if (hacc >= BEELD) begin hacc <= hacc + {11'd0, tempo} - BEELD; hx <= hx + 9'd1; end
                else hacc <= hacc + {11'd0, tempo};
                if (klaar) case (deel)
                    2'd0: begin deel <= 2'd1; over <= {4'd0, l_voor}; end
                    2'd1: begin deel <= 2'd3; over <= {8'd0, vert[19:17]}; end
                    2'd3: begin deel <= 2'd2; over <= {4'd0, l_na}; end
                    default: begin deel <= 2'd0; over <= vert[10:0]; end
                endcase else if (lijn) over <= over - 11'd1;
            end
        end
        status <= {8'd0, deel, over, hx > {1'b0, horz[7:0]} ? 2'd3 : 2'd0, 1'b0, hx > {1'b0, horz[7:0]} ? 8'd0 : horz[7:0] - hx[7:0]};
        // beide bits: FrameBaseA wist, de straal zet
        if (w_fba) begin getoond <= 0; if (deel == 2'd0) verw <= 0; end
        if (begint) verw <= 1;
        if (BEELD == 0 ? vsync : klaar && deel == 2'd2) getoond <= 1;
        if (begint || deel != 2'd0) zicht <= fba;
        if (begint) beeld_n <= beeld_n + 8'd1;
        if (rst) begin acc <= 0; hacc <= 0; hx <= 0; deel <= 0; over <= 0; verw <= 0; getoond <= 0; zicht <= 0; beeld_n <= 0; wissel <= 0; end
    end

    // ------------------------------------------------------------ vorm van het beeld; de formule voor CRTCOffset [S] tabel 5.14b andersom
    assign fmt = ctl[3:0];
    assign breed = {horz[7:0], 3'd0} + 11'd8;
    assign hoog = vert[10:0] + 11'd1;                        // LineDouble telt niet mee [A]
    wire [8:0]  fs = ctl[23] ? 9'd256 : ctl[4] ? 9'd128 : 9'd64;
    wire [13:0] wb = fmt[3] ? {1'b0, breed, 2'd0} : fmt[2] ? {2'd0, breed, 1'b0} : {3'd0, breed};
    wire [8:0]  rest = wb[8:0] & (fs - 9'd1);
    always @(posedge clk) stap <= offs[15:0] + {2'd0, wb} - {7'd0, rest} - (fba[2:0] != 0 || rest != 0 ? 16'd0 : {7'd0, fs});
endmodule
`default_nettype wire
