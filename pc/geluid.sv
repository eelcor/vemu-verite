// geluid.sv - Sound Blaster 16 met OPL3 voor pc_dos.sv: DMA-regelaar, geluidskaart, menger en regels van 64 bytes voor de ring in het geheugen.
//
// Van derden (z86_pc, niet meegeleverd): dma.v en sound/ (SB16 naar ao486, OPL3 van Greg Taylor). Hier staat wat eromheen hoort.
// Poorten 220-22F en 388-38B, IRQ 5 (of 7 en 10, via de menger), DMA 1 (8 bits) en 5 (16 bits). Ook de luidspreker van de PIT gaat mee.
// Uitvoer: 44100 paren per seconde, 16 bits met teken, links eerst, laagste byte eerst; 16 paren per regel.
`default_nettype none
module geluid (
    input  wire         clk, rst_n, a_clk,                   // a_clk: 25 MHz voor de OPL3, los van clk (zie geluid_herstel.py)
    input  wire  [27:0] hz,                                  // van clk
    input  wire  [15:0] p,                                   // poorten
    input  wire         p_rd, p_wr,
    input  wire  [7:0]  p_wd,
    output wire         mijn,                                // de poort is van ons
    output wire  [7:0]  q,
    output wire         irq5, irq7, irq10,
    input  wire         luidspreker,
    // DMA, op de ingang van z86 die zijn caches kent
    output reg          c_valid, c_write,
    output reg   [31:0] c_addr,
    output wire  [127:0] c_data,
    output wire  [15:0] c_mask,
    input  wire         c_ready, c_rv,
    input  wire  [127:0] c_rdata,
    // een volle regel; r_v blijft hoog tot r_neem, daarna is er 0,36 ms voor de volgende
    output reg          r_v, r_luid,                         // r_luid: er zit beweging in
    output reg  [511:0] r_d,
    input  wire         r_neem
);
    // ------------------------------------------------------------ DMA. Poort 80 blijft van de meldingen
    wire         c_sla = p[15:4] == 12'h000, c_mas = p[15:5] == 11'h006, c_pag = p[15:4] == 12'h008 && p[3:0] != 0;
    wire         c_sb = p[15:4] == 12'h022, c_fm = p[15:2] == 14'h00E2;
    wire [7:0]   q_dma, q_sb;
    assign mijn = c_sla || c_mas || c_pag || c_sb || c_fm;
    assign q = c_sb || c_fm ? q_sb : q_dma;
    wire [23:0]  d_a;
    wire         d_16, d_rd, d_wr, rq8, rq16, ak8, ak16;
    wire [15:0]  d_wd, sb_wd, d8_q, d16_q;
    reg          h_16;
    reg  [15:0]  h_d;
    wire [31:0]  h_w = c_rdata[32 * c_addr[3:2] +: 32];
    wire [15:0]  h_h = h_w[16 * c_addr[1] +: 16];
    // De regelaar geeft een puls; hier blijft de opdracht staan tot de z86 hem aanneemt.
    always @(posedge clk) begin
        if (c_valid && c_ready) c_valid <= 0;
        else if (!c_valid && (d_rd || d_wr)) begin c_valid <= 1; c_write <= d_wr; c_addr <= {8'd0, d_a}; h_16 <= d_16; h_d <= d_wd; end
        if (!rst_n) c_valid <= 0;
    end
    assign c_data = {8{h_16 ? h_d : {2{h_d[7:0]}}}};
    assign c_mask = (h_16 ? 16'd3 : 16'd1) << c_addr[3:0];
    dma dma (.clk(clk), .rst_n(rst_n), .io_address(p[4:0]), .io_read(p_rd), .io_readdata(q_dma), .io_write(p_wr), .io_writedata(p_wd), .io_master_cs(c_mas), .io_slave_cs(c_sla), .io_page_cs(c_pag),
        .mem_address(d_a), .mem_16bit(d_16), .mem_waitrequest(c_valid && !c_ready), .mem_read(d_rd), .mem_readdatavalid(c_rv), .mem_readdata(h_16 ? h_h : {8'd0, h_h[8 * c_addr[0] +: 8]}), .mem_write(d_wr), .mem_writedata(d_wd),
        .dma_0_req(1'b0), .dma_0_ack(), .dma_0_tc(), .dma_0_readdata(), .dma_0_writedata(8'd0),
        .dma_1_req(rq8), .dma_1_ack(ak8), .dma_1_tc(), .dma_1_readdata(d8_q[7:0]), .dma_1_writedata(sb_wd[7:0]),
        .dma_2_req(1'b0), .dma_2_ack(), .dma_2_tc(), .dma_2_readdata(), .dma_2_writedata(8'd0),
        .dma_3_req(1'b0), .dma_3_ack(), .dma_3_tc(), .dma_3_readdata(), .dma_3_writedata(8'd0),
        .dma_5_req(rq16), .dma_5_ack(ak16), .dma_5_tc(), .dma_5_readdata(d16_q), .dma_5_writedata(sb_wd),
        .dma_6_req(1'b0), .dma_6_ack(), .dma_6_tc(), .dma_6_readdata(), .dma_6_writedata(16'd0),
        .dma_7_req(1'b0), .dma_7_ack(), .dma_7_tc(), .dma_7_readdata(), .dma_7_writedata(16'd0));
    assign d8_q[15:8] = 8'd0;

    // ------------------------------------------------------------ kaart
    wire [4:0]   vm_l, vm_r, vv_l, vv_r, vf_l, vf_r;
    wire [1:0]   v_spk;
    wire [15:0]  a_ol, a_or, s_l, s_r;
    wire         a_v;
    sound kaart (.clk(clk), .clk_audio(a_clk), .rst_n(rst_n), .clock_rate(hz), .address(p[3:0]), .writedata(p_wd), .read(p_rd), .write(p_wr), .readdata(q_sb), .sb_cs(c_sb), .fm_cs(c_fm),
        .dma_req8(rq8), .dma_req16(rq16), .dma_ack(ak8 || ak16), .dma_readdata(rq16 ? d16_q : d8_q), .dma_writedata(sb_wd), .sbp(),
        .vol_master_l(vm_l), .vol_master_r(vm_r), .vol_voice_l(vv_l), .vol_voice_r(vv_r), .vol_midi_l(vf_l), .vol_midi_r(vf_r), .vol_cd_l(), .vol_cd_r(), .vol_line_l(), .vol_line_r(), .vol_spk(v_spk), .vol_en(),
        .sample_cms_l(), .sample_cms_r(), .sample_sb_l(), .sample_sb_r(), .sample_opl_l(a_ol), .sample_opl_r(a_or), .opl_v(a_v), .dsp_l(s_l), .dsp_r(s_r),
        .fm_mode(1'b1), .cms_en(1'b0), .irq_5(irq5), .irq_7(irq7), .irq_10(irq10));
    // De OPL3 geeft 49702 monsters per seconde en wij nemen er 44100. Zomaar het laatste nemen geeft gekras, dus we nemen de rechte lijn tussen de laatste twee:
    // de plaats daarop is het aantal klokken sinds het laatste, van de 503. De vraag en het antwoord gaan elk met een wisselbit over; de gegevens staan dan stil.
    reg          vr = 0, vr1 = 0, vr2 = 0, vr3 = 0, an = 0, an1 = 0, an2 = 0, an3 = 0, wil = 0;
    reg  [8:0]   a_tel = 0;
    reg  [1:0]   a_st = 0;
    reg signed [9:0]  deel;                                  // 0 tot 509 van de 512
    reg signed [15:0] o0_l, o0_r, o1_l, o1_r, van_l, van_r;  // vorige en laatste
    reg signed [16:0] ver_l, ver_r;
    reg signed [26:0] stuk;
    reg  [31:0]  o_h, o;
    always @(posedge a_clk) begin
        {vr3, vr2, vr1} <= {vr2, vr1, vr}; if (vr3 != vr2) wil <= 1;
        if (a_v) begin a_tel <= 0; o0_l <= o1_l; o0_r <= o1_r; o1_l <= a_ol; o1_r <= a_or; end else if (a_tel != 9'd502) a_tel <= a_tel + 9'd1;
        case (a_st)
            2'd0: if (wil) begin wil <= 0; a_st <= 2'd1; deel <= {1'b0, a_tel + 9'(a_tel >> 6)}; ver_l <= o1_l - o0_l; ver_r <= o1_r - o0_r; van_l <= o0_l; van_r <= o0_r; end
            2'd1: begin stuk <= ver_l * deel; a_st <= 2'd2; end
            2'd2: begin stuk <= ver_r * deel; o_h[31:16] <= van_l + 16'(stuk >>> 9); a_st <= 2'd3; end
            2'd3: begin o_h[15:0] <= van_r + 16'(stuk >>> 9); an <= !an; a_st <= 2'd0; end
        endcase
    end
    always @(posedge clk) begin {an3, an2, an1} <= {an2, an1, an}; if (an3 != an2) o <= o_h; end

    // ------------------------------------------------------------ menger: een vermenigvuldiger, zes beurten per paar. Volume 31 is 0 dB, elke stap eronder 2 dB; drie stappen zijn een halvering
    function automatic [20:0] sterkte(input [4:0] v); reg [4:0] n; reg [3:0] h; begin
        n = 5'd31 - v; h = 4'(n / 5'd3); sterkte = {h, n % 5'd3 == 0 ? 17'd65536 : n % 5'd3 == 1 ? 17'd52057 : 17'd41350}; end endfunction
    // De DSP krijgt zijn monster een eindje na zijn eigen tik, als de DMA het gebracht heeft; dat duurt steeds anders. Bij 44100 (en 22050, 11025) lopen zijn tik en de
    // onze gelijk op: vallen ze samen, dan zou er telkens een monster dubbel zijn of ontbreken. Komt het vier keer achter elkaar binnen een achtste van onze tik, dan
    // schuift de onze een kwart op, om en om later en eerder: zo blijft het gemiddeld precies 44100, ook bij snelheden die er vanzelf langs schuiven.
    reg  signed [29:0] tel;
    wire signed [29:0] hzs = {2'b00, hz};
    reg          dicht, schuif_op, kant = 0;
    reg  [1:0]   dichtbij;
    reg  [7:0]   rust;
    reg  [5:0]   stap;                                       // 63 = rust; anders beurt en fase
    reg  [63:0]  vast;                                       // alle vier van hetzelfde ogenblik
    reg  [4:0]   vol;
    reg  [20:0]  st;
    reg  signed [17:0] in, som_l, som_r;
    reg  signed [35:0] prod;
    reg  [3:0]   n;
    reg  [31:0]  vorig;
    reg  [511:0] schuif;
    reg          beweegt;
    function automatic signed [15:0] knip(input signed [17:0] x); knip = x > 18'sd32767 ? 16'sd32767 : x < -18'sd32768 ? -16'sd32768 : x[15:0]; endfunction
    wire signed [17:0] uit = 18'(prod >>> (6'd16 + 6'(st[20:17])));
    // de luidspreker: een blok rond nul, zachter dan de rest
    wire signed [17:0] spk = luidspreker ? 18'sd6000 >>> (2'd3 - v_spk) : 18'sd0;
    wire signed [17:0] kl = 18'(knip(som_l)), kr = 18'(knip(som_r));
    always @(posedge clk) begin
        if (r_neem) r_v <= 0;
        dicht <= tel < (hzs >>> 3) || tel > hzs - (hzs >>> 3);
        if (ak8 || ak16) begin dichtbij <= !dicht ? 2'd0 : dichtbij == 2'd3 ? 2'd3 : dichtbij + 2'd1; if (dicht && dichtbij == 2'd3 && rust == 0) schuif_op <= 1; end
        if (tel >= hzs) begin tel <= tel + 30'sd44100 - hzs; stap <= 0; vast <= {s_l, s_r, o}; vr <= !vr; if (rust != 0) rust <= rust - 8'd1; end
        else begin
            tel <= tel + 30'sd44100 + (!schuif_op ? 30'sd0 : kant ? hzs >>> 2 : -(hzs >>> 2)); if (schuif_op) begin schuif_op <= 0; kant <= !kant; dichtbij <= 0; rust <= ~8'd0; end
            if (stap != 6'd63) stap <= stap + 6'd1;
        end
        // beurt = stap[5:3]: SB links, SB rechts, OPL links, OPL rechts, geheel links, geheel rechts; een beurt duurt acht klokken
        case (stap[5:3])
            3'd0: begin vol <= vv_l; in <= 18'($signed(vast[63:48])); end
            3'd1: begin vol <= vv_r; in <= 18'($signed(vast[47:32])); end
            3'd2: begin vol <= vf_l; in <= 18'($signed(vast[31:16])); end
            3'd3: begin vol <= vf_r; in <= 18'($signed(vast[15:0])); end
            3'd4: begin vol <= vm_l; in <= kl; end
            default: begin vol <= vm_r; in <= kr; end
        endcase
        st <= sterkte(vol); prod <= in * $signed({1'b0, st[16:0]});
        if (stap[2:0] == 3'd6) case (stap[5:3])
            3'd0: som_l <= uit + spk;
            3'd1: som_r <= uit + spk;
            3'd2: som_l <= som_l + uit;
            3'd3: som_r <= som_r + uit;
            3'd4: som_l <= uit;
            3'd5: som_r <= uit;
            default: ;
        endcase
        if (stap == 6'd48) begin
            schuif <= {knip(som_r), knip(som_l), schuif[511:32]}; vorig <= {knip(som_r), knip(som_l)}; n <= n + 4'd1;
            if (n == 0) beweegt <= {knip(som_r), knip(som_l)} != vorig; else if ({knip(som_r), knip(som_l)} != vorig) beweegt <= 1;
        end
        if (stap == 6'd49 && n == 0) begin r_v <= 1; r_luid <= beweegt; r_d <= schuif; end
        if (!rst_n) begin tel <= 0; schuif_op <= 0; dichtbij <= 0; rust <= 0; stap <= 6'd63; n <= 0; r_v <= 0; vorig <= 0; beweegt <= 0; end
    end
endmodule
`default_nettype wire
