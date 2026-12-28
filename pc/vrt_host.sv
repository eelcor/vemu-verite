// vrt_host.sv - de kant van de Vérité die de pc ziet: PCI-configuratie, geheugenvenster, registers en FIFO-poorten.
//
// Plaats op de PCI-bus: bus 0, apparaat SLOT, bereikbaar via de poorten 0xCF8 en 0xCFC. Vensters [S] tabel 5.1:
//   0x10 geheugen van de kaart, 16 MB      0x14 registers als I/O-poorten, 256 bytes      0x18 registers in het geheugen, 256 KB
// Registers [S] tabel 5.2, voor zover gebouwd: FIFO met vier bytevolgordes, FIFOInFree, FIFOOutValid, SysStatus (Comm 3:0), MemEndian,
// Intr (alleen VertIntr, HaltIntr en FIFOErrorIntr), IntrEn, Debug (SoftReset, HoldRISC), LowWaterMark, Status, MemBase, StateIndex, Scratch, Mode,
// StateData, StepRISC en de beeldregisters (rtl/crtc.sv). StateData schrijven vervangt de instructie die klaarstaat, alleen met HoldRISC aan; lezen geeft
// die instructie (StateIndex 128) of zijn adres (129), en verder 0. De chip begint na SoftReset op RESET_PC, maar haalt pas instructies op als
// HoldRISC losgelaten wordt of StateData geschreven, want dan pas staat er een programma. Met BEELD = 0 geeft vsync de beeldwissel aan, anders
// loopt er een eigen beeldstraal; zie crtc.sv. Ontbreekt: RISCStatus (Comm 7:4 = 0), de andere interrupts, DMA, de VGA-kant en de ROM.
// Met RIJ > 0 staat er een wachtrij van 2^RIJ woorden in blok-RAM voor de FIFO van de chip. De echte chip heeft die niet. Wat een programma ervan merkt:
// FIFOInFree is 32 als rij en FIFO allebei leeg zijn (dat betekent "alles opgehaald") en anders hooguit 31. Het geheugenvenster en schrijven naar
// SysStatus en de beeldregisters wachten tot de rij leeg is, zodat er net als op de chip hooguit 32 woorden op achterlopen. Dat wachten stopt als de
// kern stilstaat of er 2^GEDULD cycli niets uit de rij gaat. SoftReset maakt de rij leeg.
// Een opdracht tegelijk: b_req blijft staan tot b_ack, dat één cyclus duurt. b_rd geldt dan.
`default_nettype none
module vrt_host #(parameter [4:0] SLOT = 5'd9, parameter integer BEELD = 0, parameter integer RIJ = 0, parameter integer GEDULD = 20) (
    input  wire         clk, rst,
    input  wire         b_req, b_we, b_io,
    input  wire  [31:2] b_addr,
    input  wire  [3:0]  b_be,
    input  wire  [31:0] b_wd,
    output reg          b_ack,
    output reg   [31:0] b_rd,
    // chip
    output wire         c_rst, c_run,
    output reg          c_vers,                              // sinds de reset nog niet losgelaten: kern_rst van de chip
    output wire         fin_push,
    output wire  [31:0] fin_din,
    input  wire  [5:0]  fin_cnt,
    output reg          fout_pop,
    input  wire  [31:0] fout_q0,
    input  wire  [3:0]  fout_cnt,
    output reg   [3:0]  sysstatus,
    input  wire         halted, pe_idle, fill_idle, mem_rust, d_issue,
    output wire         zet_v,                               // StateData en StepRISC
    output wire  [31:0] zet_d,
    input  wire         zet_ok, stap_open,
    output reg          stap,
    input  wire  [31:0] d_pc, d_insn,
    input  wire         x_req, x_we,                         // beeldregisters vanuit de RISC
    input  wire  [9:3]  x_a,
    input  wire  [31:0] x_wd,
    output wire         x_ack,
    output wire  [31:0] x_q,
    // geheugen van de kaart
    output wire         m_req, m_we,
    output wire  [31:0] m_addr,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt, m_rv,
    input  wire  [63:0] m_rdata,
    input  wire         vsync,                               // één cyclus: begin van een nieuw beeld (BEELD = 0)
    input  wire         stop,                                // het beeld wordt gelezen: nog niet wisselen (BEELD > 0)
    output wire  [31:0] zicht,                               // het beeld dat nu te zien is
    output wire  [15:0] stap_b,                              // regelafstand in bytes
    output wire  [10:0] breed, hoog,
    output wire  [3:0]  fmt,
    output wire  [7:0]  beeld_n,
    output wire  [15:0] rij_n,                               // woorden in de wachtrij
    output wire         eigen                                // Mode bit 0: het beeld van de Vérité in plaats van de VGA
);
    // ---------------------------------------------------------------- de weg naar de FIFO
    reg         duw;
    reg  [31:0] duw_d;
    wire        in_vol, in_leeg, na_rij;                     // geen plaats, alles opgehaald, deze opdracht wacht nog op de rij
    wire [5:0]  in_vrij;
    generate if (RIJ == 0) begin : g_kort
        assign fin_push = duw, fin_din = duw_d, rij_n = 16'd0, in_vol = fin_cnt[5], in_vrij = 6'd32 - fin_cnt, in_leeg = fin_cnt == 0 && !duw, na_rij = 1'b0;
    end else begin : g_rij
        (* ramstyle = "M20K, no_rw_check" *) reg [31:0] mem [0:(1 << RIJ) - 1];
        reg  [RIJ:0]    wp, wp_q, rp, n;
        reg  [31:0]     q;
        reg             p;                                   // een woord gaat nu de FIFO in, fin_cnt telt het nog niet
        reg  [GEDULD:0] tel;
        wire            haal = rp != wp_q && fin_cnt < 6'd30;   // plus het woord van p en dit: hooguit 31
        wire [RIJ:0]    rp_n = rp + haal, vrij = (1 << RIJ) - 1 - n;
        reg  [31:0]     d;
        assign fin_push = p, fin_din = d, rij_n = n;
        assign in_vol = vrij == 0;
        assign in_leeg = n == 0 && !duw && !p && fin_cnt == 0;
        assign in_vrij = in_leeg ? 6'd32 : vrij > 31 ? 6'd31 : vrij[5:0];
        assign na_rij = (n != 0 || duw) && c_run && !halted && !tel[GEDULD];
        always @(posedge clk) begin
            if (duw) mem[wp[RIJ-1:0]] <= duw_d;
            q <= mem[rp_n[RIJ-1:0]];                         // wp_q loopt een cyclus achter: dan staat het woord er al
            wp_q <= wp; p <= haal; d <= q;
            wp <= wp + duw; rp <= rp_n; n <= n + duw - haal;
            tel <= haal || duw || n == 0 ? 0 : tel[GEDULD] ? tel : tel + 1'b1;
            if (c_rst) begin wp <= 0; wp_q <= 0; rp <= 0; n <= 0; p <= 0; tel <= 0; end
        end
    end endgenerate

    localparam KLAAR = 2'd0, VRAAG = 2'd1, WACHT = 2'd2, ZET = 2'd3;
    reg  [1:0]  fase;
    reg  [31:0] cf8;
    reg  [7:0]  bar0, irq, debug, stateix, scratch1, mode;
    reg  [23:0] bar1;
    reg  [13:0] bar2;
    reg  [2:0]  cmd;                                         // 0 = I/O, 1 = geheugen, 2 = busmaster (bewaard)
    reg  [1:0]  memendian;
    reg  [4:0]  lowwater;
    reg  [15:0] intren, scratch;
    reg         i_vert, i_halt, i_fifo, halted_q;
    reg  [6:0]  rust_n;

    function [31:0] draai(input [31:0] x, input [1:0] s);    // 1: B3<->B0 en B2<->B1, 2: B3<->B2 en B1<->B0, 3: B3<->B1 en B2<->B0
        case (s)
            2'd0: draai = x;
            2'd1: draai = {x[7:0], x[15:8], x[23:16], x[31:24]};
            2'd2: draai = {x[23:16], x[31:24], x[7:0], x[15:8]};
            default: draai = {x[15:0], x[31:16]};
        endcase
    endfunction
    function [3:0] draai4(input [3:0] x, input [1:0] s);
        case (s)
            2'd0: draai4 = x;
            2'd1: draai4 = {x[0], x[1], x[2], x[3]};
            2'd2: draai4 = {x[2], x[3], x[0], x[1]};
            default: draai4 = {x[1:0], x[3:2]};
        endcase
    endfunction
    function [31:0] meng(input [31:0] oud, input [31:0] nieuw, input [3:0] be);
        meng = {be[3] ? nieuw[31:24] : oud[31:24], be[2] ? nieuw[23:16] : oud[23:16], be[1] ? nieuw[15:8] : oud[15:8], be[0] ? nieuw[7:0] : oud[7:0]};
    endfunction

    // ---------------------------------------------------------------- waar gaat het heen
    wire        op_cf8 = b_io && b_addr[31:2] == 30'h33E && &b_be;
    wire        op_cfc = b_io && b_addr[31:2] == 30'h33F;
    wire        wij    = cf8[31] && cf8[23:8] == {8'd0, SLOT, 3'd0};
    wire        op_io  = b_io && cmd[0] && b_addr[31:8] == bar1;
    wire        op_mm  = !b_io && cmd[1] && b_addr[31:18] == bar2;
    wire        op_ven = !b_io && cmd[1] && b_addr[31:24] == bar0 && !op_mm;
    wire        op_fifo = (op_io && b_addr[7:4] == 4'd0) || (op_mm && !b_addr[17]);
    wire        op_reg = (op_io || (op_mm && b_addr[17])) && !op_fifo;
    wire [1:0]  volg   = op_mm ? b_addr[16:15] : b_addr[3:2];
    wire        op_na  = op_ven || (op_reg && b_we && (b_addr[7:6] == 2'b10 || b_addr[7:2] == 6'h10));   // pas na alles wat in de rij staat
    wire        gaat   = fase == KLAAR && b_req && !b_ack && !(op_na && na_rij);
    wire        op_zet = op_reg && b_we && b_addr[7:2] == 6'h19 && debug[1] && !debug[0];
    assign zet_v = fase == ZET;
    assign zet_d = b_wd;
    assign eigen = mode[0];
    wire [31:0] beeld_q;
    wire        wissel;
    vrt_crtc #(.BEELD(BEELD)) crtc (.clk(clk), .rst(rst), .h_v(gaat && op_reg && b_addr[7:6] == 2'b10), .h_we(b_we), .h_a(b_addr[5:2]), .h_be(b_be), .h_wd(b_wd), .h_q(beeld_q),
        .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q), .vsync(vsync), .stop(stop), .wissel(wissel), .zicht(zicht), .stap(stap_b),
        .breed(breed), .hoog(hoog), .fmt(fmt), .beeld_n(beeld_n));

    // ---------------------------------------------------------------- Status [S] 5.9
    // De kern meldt niet dat hij op de FIFO wacht. Hij heet hier stil als de FIFO leeg is en er 64 cycli niets gebeurt [A].
    wire        stil = rust_n[6];
    wire        engines = pe_idle && fill_idle;
    wire        held = debug[1] && engines && mem_rust;
    wire        fifostall = stil && !halted && !held;
    wire [7:0]  status = {(halted || held || fifostall) && engines, 2'b00, fifostall, fill_idle, pe_idle, held, halted};
    assign c_rst = rst || debug[0];
    assign c_run = !debug[1];

    reg  [31:0] r;
    always @* begin
        r = 32'd0;
        if (op_cf8) r = cf8;
        else if (op_cfc) begin
            r = ~32'd0;
            if (wij) case (cf8[7:2])
                6'h00: r = 32'h2000_1163;
                6'h01: r = {29'd0, cmd};
                6'h02: r = 32'h0300_0000;                    // beeldschermkaart
                6'h04: r = {bar0, 24'd0};
                6'h05: r = {bar1, 8'd1};
                6'h06: r = {bar2, 18'd0};
                6'h0F: r = {16'd0, 8'd1, irq};               // pen INTA#
                default: r = 32'd0;
            endcase
        end else if (op_fifo) r = fout_cnt == 0 ? ~32'd0 : draai(fout_q0, volg);
        else if (op_reg) case (b_addr[7:2])
            6'h10: r = {6'd0, memendian, 4'd0, sysstatus, 4'd0, fout_cnt, 2'd0, in_vrij};
            6'h11: r = {intren, 11'd0, i_fifo, i_halt, 2'd0, i_vert};
            6'h12: r = {8'd0, status, 3'd0, lowwater, debug[7:3], stap_open || stap, debug[1:0]};
            6'h17: r = {8'd0, bar0, 16'd0};
            6'h18: r = {24'd0, stateix};
            6'h1C: r = {scratch1, mode, scratch};
            6'h19: r = stateix == 8'd128 ? d_insn : stateix == 8'd129 ? d_pc : 32'd0;
            default: r = b_addr[7:6] == 2'b10 ? beeld_q : 32'd0;
        endcase
        else r = ~32'd0;                                     // niemand thuis
    end

    // ---------------------------------------------------------------- geheugenvenster: het woord op adresbit 2 = 0 staat boven
    wire [3:0]  be_d = draai4(b_be, memendian);
    assign m_req = fase == VRAAG;
    assign m_we = b_we;
    assign m_addr = {8'd0, b_addr[23:3], 3'd0};
    assign m_be = !b_we ? 8'hFF : b_addr[2] ? {4'd0, be_d} : {be_d, 4'd0};
    assign m_wdata = {2{draai(b_wd, memendian)}};

    always @(posedge clk) begin
        b_ack <= 0; duw <= 0; fout_pop <= 0; stap <= 0;
        halted_q <= halted;
        if (halted && !halted_q) i_halt <= 1;
        rust_n <= (d_issue || !mem_rust || !engines || !in_leeg || c_rst || !c_run) ? 7'd0 : stil ? rust_n : rust_n + 7'd1;
        if (c_rst) c_vers <= 1; else if (c_run || zet_v) c_vers <= 0;
        case (fase)
            KLAAR: if (gaat) begin
                b_rd <= r;
                if (op_ven) fase <= VRAAG; else if (op_zet) fase <= ZET; else b_ack <= 1;
                if (op_fifo) begin
                    if (b_we) begin
                        if (in_vol) i_fifo <= 1; else begin duw <= 1; duw_d <= draai(b_wd, volg); end
                    end else if (fout_cnt == 0) i_fifo <= 1; else fout_pop <= 1;
                end
                if (b_we && op_cf8) cf8 <= b_wd;
                if (b_we && op_cfc && wij) case (cf8[7:2])
                    6'h01: if (b_be[0]) cmd <= b_wd[2:0];
                    6'h04: if (b_be[3]) bar0 <= b_wd[31:24];
                    6'h05: begin if (b_be[3]) bar1[23:16] <= b_wd[31:24]; if (b_be[2]) bar1[15:8] <= b_wd[23:16]; if (b_be[1]) bar1[7:0] <= b_wd[15:8]; end
                    6'h06: begin if (b_be[3]) bar2[13:6] <= b_wd[31:24]; if (b_be[2]) bar2[5:0] <= b_wd[23:18]; end
                    6'h0F: if (b_be[0]) irq <= b_wd[7:0];
                    default: ;
                endcase
                if (b_we && op_reg) case (b_addr[7:2])
                    6'h10: begin if (b_be[2]) sysstatus <= b_wd[19:16]; if (b_be[3]) memendian <= b_wd[25:24]; end
                    6'h11: begin
                        if (b_be[0] && b_wd[0]) i_vert <= 0;
                        if (b_be[0] && b_wd[3]) i_halt <= 0;
                        if (b_be[0] && b_wd[4]) i_fifo <= 0;
                        intren <= meng({intren, 16'd0}, b_wd, b_be) >> 16;
                    end
                    6'h12: begin if (b_be[0]) begin debug <= {2'b00, b_wd[5:3], 1'b0, b_wd[1:0]}; stap <= b_wd[2] && b_wd[1]; end if (b_be[1]) lowwater <= b_wd[12:8]; end
                    6'h18: if (b_be[0]) stateix <= b_wd[7:0];
                    6'h1C: {scratch1, mode, scratch} <= meng({scratch1, mode, scratch}, b_wd, b_be);
                    default: ;
                endcase
            end
            VRAAG: if (m_gnt) begin fase <= b_we ? KLAAR : WACHT; b_ack <= b_we; end
            WACHT: if (m_rv) begin b_rd <= draai(b_addr[2] ? m_rdata[31:0] : m_rdata[63:32], memendian); b_ack <= 1; fase <= KLAAR; end
            default: if (zet_ok) begin b_ack <= 1; fase <= KLAAR; end
        endcase
        if (wissel) i_vert <= 1;
        if (rst) begin
            duw <= 0; fase <= KLAAR; cf8 <= 0; bar0 <= 0; bar1 <= 0; bar2 <= 0; irq <= 0; cmd <= 0; debug <= 8'h02; stateix <= 0; scratch <= 0; scratch1 <= 0; mode <= 8'h02;
            memendian <= 0; lowwater <= 0; intren <= 0; i_vert <= 0; i_halt <= 0; i_fifo <= 0; halted_q <= 0; sysstatus <= 0; rust_n <= 0;
        end
    end
endmodule
`default_nettype wire
