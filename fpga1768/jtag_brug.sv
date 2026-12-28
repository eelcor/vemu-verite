// jtag_brug.sv - geheugen, opdrachten en besturing van de chip over de JTAG-kabel, met de gewone gebruikersinstructies van Altera.
//
// USER1 (IR 0x00E), 64 bits: eruit komt het gekozen statuswoord, erin gaat {24'b0, op[7:0], arg[31:0]}; uitgevoerd bij Update-DR.
//   op 0 niets  1 leesadres  2 schrijfadres  3 besturing (arg[0] = chip loopt)  4 stroom gaat naar de opdrachtrij  5 één opdrachtwoord  6 kies status
// USER0 (IR 0x00C), n x 64 bits: lezen vanaf het leesadres of schrijven vanaf het schrijfadres (of naar de opdrachtrij, twee woorden per keer).
//   Het eerste byte op de draad hoort bij het laagste adres; van elk byte gaat bit 0 eerst.
// De TAP wordt hier zelf gevolgd uit TMS en TDI. De brug gaat ervan uit dat de FPGA het enige apparaat in de keten is.
`default_nettype none
module jtag_brug (
    input  wire         tck, tms, tdi,
    output wire         tdo,
    input  wire         clk, rst,
    output reg          op_v,
    output reg   [7:0]  op,
    output reg   [31:0] arg,
    input  wire  [63:0] status,
    // geheugen: één aanvraag tegelijk
    output reg          m_req, m_we,
    output reg   [31:0] m_addr,
    output reg   [63:0] m_wdata,
    input  wire         m_gnt, m_rv,
    input  wire  [63:0] m_rdata,
    output reg          q_v,                                 // naar de opdrachtrij
    output reg   [63:0] q_d
);
    localparam TLR = 4'd0, RTI = 4'd1, SDR = 4'd2, CDR = 4'd3, SHD = 4'd4, E1D = 4'd5, PDR = 4'd6, E2D = 4'd7, UDR = 4'd8,
               SIR = 4'd9, CIR = 4'd10, SHI = 4'd11, E1I = 4'd12, PIR = 4'd13, E2I = 4'd14, UIR = 4'd15;
    reg  [3:0]  tap = TLR;
    reg  [9:0]  ir_s = 10'h006, ir = 10'h006;
    always @(posedge tck) begin
        case (tap)
            TLR: tap <= tms ? TLR : RTI;  RTI: tap <= tms ? SDR : RTI;
            SDR: tap <= tms ? SIR : CDR;  CDR: tap <= tms ? E1D : SHD;  SHD: tap <= tms ? E1D : SHD;  E1D: tap <= tms ? UDR : PDR;
            PDR: tap <= tms ? E2D : PDR;  E2D: tap <= tms ? UDR : SHD;  UDR: tap <= tms ? SDR : RTI;
            SIR: tap <= tms ? TLR : CIR;  CIR: tap <= tms ? E1I : SHI;  SHI: tap <= tms ? E1I : SHI;  E1I: tap <= tms ? UIR : PIR;
            PIR: tap <= tms ? E2I : PIR;  E2I: tap <= tms ? UIR : SHI;  default: tap <= tms ? SDR : RTI;
        endcase
        if (tap == TLR) ir <= 10'h006;
        if (tap == SHI) ir_s <= {tdi, ir_s[9:1]};
        if (tap == UIR) ir <= ir_s;
    end
    function [63:0] draai(input [63:0] x);                   // eerste byte op de draad = bits 7:0 = laagste adres = bits 63:56
        draai = {x[7:0], x[15:8], x[23:16], x[31:24], x[39:32], x[47:40], x[55:48], x[63:56]};
    endfunction

    // ------------------------------------------------------------ TCK-kant
    reg  [63:0] sr, w_d, c_d;
    reg  [5:0]  tel;
    reg         r_t = 0, w_t = 0, c_t = 0;                   // wisselen = nieuw leeswoord gebruikt, schrijfwoord klaar, opdracht klaar
    reg  [63:0] r_d;                                         // klokdomein clk; staat stil zolang r_t niet wisselt
    wire        u0 = ir == 10'h00C, u1 = ir == 10'h00E;
    wire [63:0] erin = {tdi, sr[63:1]};
    assign tdo = sr[0];
    always @(posedge tck) begin
        if (tap == CDR) begin
            tel <= 0;
            if (u1) sr <= status;
            if (u0) begin sr <= draai(r_d); r_t <= !r_t; end
        end
        if (tap == SHD) begin
            sr <= erin; tel <= tel + 6'd1;
            if (u0 && tel == 6'd63) begin sr <= draai(r_d); r_t <= !r_t; w_d <= draai(erin); w_t <= !w_t; end
        end
        if (tap == UDR && u1) begin c_d <= sr; c_t <= !c_t; end
    end

    // ------------------------------------------------------------ clk-kant
    reg  [3:0]  rs, ws, cs;
    wire        r_nu = rs[3] != rs[2], w_nu = ws[3] != ws[2], c_nu = cs[3] != cs[2];
    reg  [31:0] ra, wa;
    reg         naar_rij, lees, haal, leesstand, open;
    always @(posedge clk) begin
        rs <= {rs[2:0], r_t}; ws <= {ws[2:0], w_t}; cs <= {cs[2:0], c_t};
        op_v <= 0; q_v <= 0;
        if (c_nu) begin
            op_v <= 1; op <= c_d[39:32]; arg <= c_d[31:0];
            case (c_d[39:32])
                8'd1: begin ra <= {c_d[31:3], 3'b0}; leesstand <= 1; haal <= 1; end
                8'd2: begin wa <= {c_d[31:3], 3'b0}; leesstand <= 0; naar_rij <= 0; end
                8'd4: begin leesstand <= 0; naar_rij <= 1; end
                default: ;
            endcase
        end
        if (r_nu && leesstand) begin ra <= ra + 32'd8; haal <= 1; end
        if (w_nu && !leesstand) begin
            if (naar_rij) begin q_v <= 1; q_d <= w_d; end
            else begin m_req <= 1; m_we <= 1; m_addr <= wa; m_wdata <= w_d; wa <= wa + 32'd8; end
        end else if (haal && !m_req && !open) begin haal <= 0; m_req <= 1; m_we <= 0; m_addr <= ra; end
        else if (m_req && m_gnt) begin m_req <= 0; open <= !m_we; end
        if (m_rv) begin r_d <= m_rdata; open <= 0; end
        if (rst) begin m_req <= 0; open <= 0; haal <= 0; leesstand <= 0; naar_rij <= 0; rs <= 0; ws <= 0; cs <= 0; end
    end
endmodule

// 4 MB blok-RAM in 16 banken, met registers voor en na het geheugen. Antwoord na 5 cycli, elke cyclus een aanvraag.
module ram_1768 (
    input  wire         clk, rst, m_req, m_we,
    input  wire  [31:0] m_addr,
    input  wire  [7:0]  m_be,
    input  wire  [63:0] m_wdata,
    output wire         m_rv,
    output reg   [63:0] m_rdata
);
    reg         we;
    reg  [15:0] kies;
    reg  [14:0] a;
    reg  [7:0]  be;
    reg  [63:0] d;
    reg  [5:1]  v;
    reg  [4:0]  bk [1:4];
    wire [63:0] q [0:15];
    reg  [63:0] tus [0:3];
    integer i;
    assign m_rv = v[5];
    always @(posedge clk) begin
        we <= m_req && m_we && m_addr[31:22] == 0; kies <= 16'd1 << m_addr[21:18]; a <= m_addr[17:3]; be <= m_be; d <= m_wdata;
        v <= rst ? 5'd0 : {v[4:1], m_req && !m_we};
        bk[1] <= {m_addr[31:22] != 0, m_addr[21:18]};
        for (i = 2; i <= 4; i = i + 1) bk[i] <= bk[i - 1];
        for (i = 0; i < 4; i = i + 1) tus[i] <= q[4 * i + bk[3][1:0]];
        m_rdata <= bk[4][4] ? 64'd0 : tus[bk[4][3:2]];
    end
    genvar g;
    generate for (g = 0; g < 16; g = g + 1) begin : bank
        ram_bank b (.clk(clk), .we(we && kies[g]), .a(a), .be(be), .d(d), .q(q[g]));
    end endgenerate
endmodule

// 2^A x 64 met byte-schrijven; gegevens twee cycli na het adres
module ram_bank #(parameter A = 15) (input wire clk, we, input wire [A-1:0] a, input wire [7:0] be, input wire [63:0] d, output wire [63:0] q);
`ifdef QUARTUS
    altera_syncram #(.operation_mode("SINGLE_PORT"), .width_a(64), .widthad_a(A), .numwords_a(1 << A), .width_byteena_a(8), .byte_size(8),
        .outdata_reg_a("CLOCK0"), .ram_block_type("M20K"), .intended_device_family("Arria 10"), .lpm_type("altera_syncram"),
        .read_during_write_mode_port_a("DONT_CARE"), .power_up_uninitialized("FALSE")) ram (
        .clock0(clk), .address_a(a), .wren_a(we), .byteena_a(be), .data_a(d), .q_a(q));
`else
    reg [63:0] mem [0:(1 << A) - 1];
    reg [63:0] q1, q2;
    integer i;
    initial for (i = 0; i < (1 << A); i = i + 1) mem[i] = 0;
    assign q = q2;
    always @(posedge clk) begin
        if (we) for (i = 0; i < 8; i = i + 1) if (be[i]) mem[a][8 * i +: 8] <= d[8 * i +: 8];
        q1 <= mem[a]; q2 <= q1;
    end
`endif
endmodule
`default_nettype wire
