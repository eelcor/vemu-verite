// voodoo2_tmus.sv - twee textuureenheden van zSST achter elkaar, met de aansluitingen van één. pc/zsst_herstel.py zet deze module in sst1_device.sv voor een Voodoo 2.
//
// Zoals op de kaart [B]: de tweede eenheid (TMU1) neemt eerst zijn punt uit de textuur en geeft de uitkomst door aan de eerste (TMU0), die hem met zijn eigen punt
// mengt. Zo kost een vlak met twee texturen één doorgang. Het punt voor TMU0 wacht zolang in een rij. Gebruikt TMU0 de uitkomst van TMU1 niet, dan slaan we die over.
// Elke eenheid heeft zijn eigen textuurgeheugen: TMU0 vanaf memory_base, TMU1 4 MB verder. Geheugenlabels: bit 6 zegt welke eenheid (bit 7 is al 1 voor texturen).
// Met bit 18 van trexInit1 stuurt een eenheid zijn configuratie als kleur; daarmee telt Glide de eenheden. 0xD1: versie 1, en een tweede eenheid met versie 1;
// met keuze 5 (bits 25:23) de nieuwe versienummers: 0x101 [A: zoals MAME en de Glide-bron ze gebruiken].
`timescale 1ns/1ps
module voodoo2_tmus (
    input  logic clk, reset_n, memory_enable,
    input  logic [39:0] memory_base,
    input  logic [23:0] memory_size,
    input  logic command_valid, output logic command_ready, input sst1_pkg::sst1_texture_command_t command,
    input  logic sample_valid, output logic sample_ready, input sst1_pkg::sst1_texture_sample_t sample,
    output logic result_valid, input logic result_ready, output sst1_pkg::sst1_texture_result_t result,
    output logic mem_req_valid, input logic mem_req_ready, output sst1_pkg::sst1_mem_req_t mem_req,
    input  logic mem_rsp_valid, output logic mem_rsp_ready, input sst1_pkg::sst1_mem_rsp_t mem_rsp,
    output logic idle, output sst1_pkg::sst1_tmu_perf_events_t perf_events);
    import sst1_pkg::*;
    logic c0, c1, s0, s1, sr0, sr1, r1, q0, q1, qr0, qr1, a0, a1, i0, i1, beurt, kies1;
    sst1_texture_command_t k1; sst1_texture_sample_t p0, p1; sst1_texture_result_t u0, u1; sst1_mem_req_t g0, g1; sst1_mem_rsp_t m1;

    logic beide, vol, leeg, erin, eruit;

    // --- texturen en tabellen laden: command.tmu zegt voor wie; voor allebei tegelijk mag alleen als ze allebei kunnen
    assign command_ready = (c0 || !command.tmu[0]) && (c1 || !command.tmu[1]) && leeg;
    always_comb begin k1 = command; k1.aperture_offset[22:21] = 2'b00; k1.state.tmu_state = command.state.tmu1_state; end

    // --- de weg van een punt
    logic [31:0] tm;
    assign tm = sample.state.tmu_state[0];
    assign beide = !(tm[12] && tm[21] && tm[16:14] != 3'd2 && tm[25:23] != 3'd2);          // TMU0 mengt met wat er van TMU1 komt
    (* ramstyle = "MLAB, no_rw_check" *) logic [211:0] wacht [0:63];
    logic [6:0] ww, wr; logic [211:0] kop;
    assign leeg = ww == wr; assign vol = ww - wr == 7'd64; assign kop = wacht[wr[5:0]];
    always_comb begin
        p1 = sample; p1.s_over_w = sample.s1; p1.t_over_w = sample.t1; p1.one_over_w = sample.w1; p1.other_rgb = '0; p1.other_alpha = '0;
        p1.dsdx = sample.state.stw1[3][31:0]; p1.dtdx = sample.state.stw1[4][31:0]; p1.dwdx = sample.state.stw1[5][31:0];
        p1.dsdy = sample.state.stw1[6][31:0]; p1.dtdy = sample.state.stw1[7][31:0]; p1.dwdy = sample.state.stw1[8][31:0];
        p1.state.tmu_state = sample.state.tmu1_state;
        p0 = sample;                                         // de hellingen en de toestand staan stil zolang de driehoek duurt
        if (beide) begin {p0.pixel_x, p0.pixel_y, p0.s_over_w, p0.t_over_w, p0.one_over_w} = kop; p0.other_rgb = u1.rgb; p0.other_alpha = u1.alpha; end
    end
    assign s1 = beide && sample_valid && !vol;
    assign s0 = beide ? r1 && !leeg : sample_valid;
    assign sample_ready = beide ? sr1 && !vol : sr0;
    assign erin = s1 && sr1; assign eruit = beide && s0 && sr0;
    always_ff @(posedge clk) begin
        if (erin) begin wacht[ww[5:0]] <= {sample.pixel_x, sample.pixel_y, sample.s_over_w, sample.t_over_w, sample.one_over_w}; ww <= ww + 7'd1; end
        if (eruit) wr <= wr + 7'd1;
        if (!reset_n) begin ww <= '0; wr <= '0; end
    end
    always_comb begin
        result = u0;
        if (sample.state.tmu_state[8][18]) begin result.rgb = sample.state.tmu_state[8][25:23] == 3'd5 ? 24'h000101 : 24'h0000D1; result.alpha = 8'hFF; end
    end

    // --- geheugen: om en om
    assign kies1 = q1 && (!q0 || !beurt);
    assign mem_req_valid = q0 || q1;
    always_comb begin mem_req = kies1 ? g1 : g0; mem_req.tag[6] = kies1; m1 = mem_rsp; m1.tag[6] = 1'b0; end
    assign qr1 = mem_req_ready && kies1, qr0 = mem_req_ready && !kies1 && q0;
    assign mem_rsp_ready = mem_rsp.tag[6] ? a1 : a0;
    always_ff @(posedge clk) if (!reset_n) beurt <= 1'b0; else if (mem_req_valid && mem_req_ready) beurt <= kies1;
    assign idle = i0 && i1 && leeg;

    sst1_tmu t0 (.clk, .reset_n, .memory_enable, .memory_base, .memory_size, .command_valid(command_valid && command_ready && command.tmu[0]), .command_ready(c0), .command,
        .sample_valid(s0), .sample_ready(sr0), .sample(p0), .result_valid, .result_ready, .result(u0),
        .mem_req_valid(q0), .mem_req_ready(qr0), .mem_req(g0), .mem_rsp_valid(mem_rsp_valid && !mem_rsp.tag[6]), .mem_rsp_ready(a0), .mem_rsp, .idle(i0), .perf_events);
    sst1_tmu t1 (.clk, .reset_n, .memory_enable, .memory_base(memory_base + 40'h400000), .memory_size, .command_valid(command_valid && command_ready && command.tmu[1]), .command_ready(c1), .command(k1),
        .sample_valid(s1), .sample_ready(sr1), .sample(p1), .result_valid(r1), .result_ready(sr0 && !leeg), .result(u1),
        .mem_req_valid(q1), .mem_req_ready(qr1), .mem_req(g1), .mem_rsp_valid(mem_rsp_valid && mem_rsp.tag[6]), .mem_rsp_ready(a1), .mem_rsp(m1), .idle(i1), .perf_events());
endmodule
