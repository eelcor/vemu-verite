// pc_dos.sv - pc voor DOS: z86 met caches, PIC, PIT, RTC, toetsenbord, IDE-schijf, VGA en geluid (GELUID = 1). Zie docs/DOS_PLAN.md.
//
// Werkgeheugen (MB = 16, 32, 64 of 128, vanaf adres 0) en schijf (vanaf SCHIJF) liggen in één geheugen buiten deze module: de poort g_*, zoals die van ddr4_mem.sv.
// De host zet voor het starten de video-BIOS op C0000 en de BIOS op F0000, en leest tekst uit B8000. A0000-BFFFF is van de VGA en gaat nooit door de caches.
// Van derden (niet meegeleverd): z86 en uit z86_pc de PIC, PIT, RTC en I/O-brug, en met geluid ook de DMA, SB16 en OPL3. Bouwen met Z86_L2, Z86_HARDWARE en Z86_PROFILE_LITE.
`default_nettype none
module pc_dos #(parameter [27:0] HZ = 28'd50_000_000, HZ1 = HZ, HZ2 = HZ, HZ3 = HZ, parameter [30:0] SCHIJF = 31'h1000_0000, LOGBOEK = 31'h0FF8_0000, parameter integer PCI = 0, MB = 16, GELUID = 0, parameter [30:0] RING = 31'h0FF0_0000) (     // PCI = 1: een kaart op de poort b_*, met een venster van 32 MB vanaf E0000000; 2: meer kaarten, 64 MB
    input  wire         clk, rst_n,                          // klok van de pc
    input  wire  [1:0]  stand,                               // welke klok: HZ, HZ1, HZ2 of HZ3; alleen veranderen tijdens de reset
    input  wire  [27:0] sectoren,                            // grootte van de schijf; 0 = geen schijf
    input  wire  [15:0] cilinders,
    output wire         halted,
    output wire  [31:0] eip,
    output reg   [7:0]  post,                                // laatste byte naar poort 80
    output reg          tekst_v,                             // byte naar poort 402: meldingen van de BIOS
    output reg   [7:0]  tekst,
    output wire  [15:0] scherm, cursor,                      // CRTC 0C-0F: begin van het beeld en plaats van de cursor
    input  wire         g_clk, g_rst,                        // klok van het geheugen
    output reg          g_req, g_we,
    output reg   [30:0] g_addr,
    input  wire         a_clk,                               // GELUID = 1: 25 MHz voor de OPL3 (pc/geluid.sv)
    output reg   [31:0] gel_n, gel_luid,                     // regels van 16 paren (64 bytes) geluid tot nu toe, en tot en met de laatste met beweging. Regel k staat op RING + 64 * (k mod 4096)
    output reg   [31:0] log_n,                               // geschreven sectoren tot nu toe. Nummer k staat op LOGBOEK + 8 * (k mod 65536); eerst de sector, dan het logboek, dan de teller
    output wire  [7:0]  g_be,
    output wire  [63:0] g_wd,
    input  wire         g_gnt, g_rv,                         // antwoorden in volgorde
    input  wire  [63:0] g_rd,
    input  wire         t_v,                                 // toets (set 1), in de klok van het geheugen
    input  wire  [7:0]  t_d,
    // VGA, in de klok van het geheugen: hele beelden (RGB565) naar het beeldgeheugen, zie pc/vga.sv
    input  wire         vb_stop, vb_gnt,
    output wire         vb_req,
    output wire  [31:0] vb_addr, vga_zicht,
    output wire  [63:0] vb_wd,
    output wire  [10:0] vga_breed, vga_hoog,
    output wire  [7:0]  vga_n,
    output wire         vga_tekst,
    // PCI, in de klok van het geheugen, zie vrt_host.sv: alles boven het werkgeheugen dat niet door de caches gaat (die nemen de eerste 128 MB), en de poorten CF8-CFF en C000-FFFF
    output reg          b_req, bus_we, bus_io,
    output reg   [31:2] bus_addr,
    output reg   [3:0]  bus_be,
    output reg   [31:0] bus_wd,
    input  wire         b_ack,
    input  wire  [31:0] b_rd
);
    // ------------------------------------------------------------ processor
    wire [31:2]  addr;
    wire [3:0]   be;
    wire [31:0]  dout;
    wire         valid, write, io, inta, intr, a20, dood;
    reg          m_resp;
    reg  [31:0]  m_din;
    wire [39:0]  araddr, awaddr;
    wire [7:0]   arlen;
    wire         arvalid, awvalid, wvalid, wlast, rready, bready;
    wire [127:0] wdata;
    wire [15:0]  wstrb;
    reg          rvalid, rlast, bvalid;
    reg  [127:0] rdata;
    wire         ar_ok, aw_ok, w_ok, d_ok;                   // d = losse geheugenactie van de processor, buiten de caches om
    wire         kb_herstart;
    reg  [8:0]   rst_tel;                                    // herstart van alleen de processor
    reg          cpu_rst_n, klaar;                           // klaar = de CMOS is gevuld
    always @(posedge clk) begin
        if (!rst_n || !klaar || kb_herstart || dood) rst_tel <= 0; else if (!rst_tel[8]) rst_tel <= rst_tel + 9'd1;
        cpu_rst_n <= rst_n && rst_tel[8];
    end
    wire         io_klaar, inta_klaar;
    wire [31:0]  io_din, inta_din;
    wire         m_nu = valid && !io && !inta;
    wire         co_v, co_we, co_ok, co_rv;                  // DMA van de geluidskaart, langs de caches van de processor
    wire [31:0]  co_a;
    wire [127:0] co_wd, co_rd;
    wire [15:0]  co_be;
    z86_top #(.PROTECT_UMA_ROM(1), .DCACHE_SET_BITS(7), .ICACHE_SET_BITS(7), .ENABLE_X87(1), .CLOCK_RATE_MHZ(7'd50),
        // E0000000-E1FFFFFF is het venster van kaarten: daar beantwoordt z86 een leesactie nooit uit zijn schrijfbuffer. De ROM zet de Vérité daar neer.
        .ENABLE_DEVICE_MMIO(PCI != 0), .DEVICE_MMIO_MASK(PCI > 1 ? 32'hFC00_0000 : 32'hFE00_0000)) cpu (
        .clk(clk), .reset_n(cpu_rst_n), .memory_reset_n(rst_n), .device_mmio_enable(PCI != 0), .device_mmio_base(32'hE000_0000),
        .addr(addr), .be(be), .burstcount(), .line_read(), .din(inta ? inta_din : io_pci ? p_rd_q : io ? io_din : m_din), .line_din(128'd0), .dout(dout), .valid(valid),
        .ready(inta ? inta_klaar : io_pci ? iop_klaar : io ? io_klaar : d_ok), .write(write), .io(io), .resp_valid(inta ? inta_klaar : io_pci ? iop_klaar && !write : io ? io_klaar && !write : m_resp), .line_resp_valid(1'b0),
        .intr(intr), .nmi(1'b0), .inta(inta), .snoop_addr(32'd0), .snoop_valid(1'b0), .a20_enable(a20),
        .cpu_speed_sel(2'b00), .single_step(1'b0), .dbg_CS(), .dbg_EIP(eip), .dbg_CS_base(), .dbg_pe(), .dbg_vm(), .dbg_x87_state(), .dbg_sel(5'd0), .dbg_data(),
        .dbg_retire_valid(), .dbg_retire_pc0(), .dbg_retire_pc1(), .dbg_retire_pc2(), .dbg_event_valid(), .dbg_event_vector(), .dbg_halted(halted), .dbg_faulted(),
        .dbg_ms_uip(), .dbg_fetch_valid(), .dbg_fetch_pc(), .triple_fault_reset(dood),
        .memory_base(40'd0), .cache_invalidate(1'b0), .cache_ready(), .memory_idle(), .coherent_available(), .coherent_valid(co_v), .coherent_ready(co_ok), .coherent_write(co_we),
        .coherent_address({co_a[31:2], 2'b00}), .coherent_size(3'd2), .coherent_data(co_wd), .coherent_mask(co_be), .coherent_response_valid(co_rv), .coherent_response_data(co_rd),
        .l2_hits(), .l2_misses(), .l2_fill_beats(), .l2_read_beats(), .l2_errors(), .bus_debug(),
        .m_axi_awid(), .m_axi_awaddr(awaddr), .m_axi_awlen(), .m_axi_awsize(), .m_axi_awburst(), .m_axi_awlock(), .m_axi_awcache(), .m_axi_awprot(), .m_axi_awqos(),
        .m_axi_awvalid(awvalid), .m_axi_awready(aw_ok), .m_axi_wdata(wdata), .m_axi_wstrb(wstrb), .m_axi_wlast(wlast), .m_axi_wvalid(wvalid), .m_axi_wready(w_ok),
        .m_axi_bid(1'b0), .m_axi_bresp(2'b00), .m_axi_bvalid(bvalid), .m_axi_bready(bready),
        .m_axi_arid(), .m_axi_araddr(araddr), .m_axi_arlen(arlen), .m_axi_arsize(), .m_axi_arburst(), .m_axi_arlock(), .m_axi_arcache(), .m_axi_arprot(), .m_axi_arqos(),
        .m_axi_arvalid(arvalid), .m_axi_arready(ar_ok), .m_axi_rid(1'b0), .m_axi_rdata(rdata), .m_axi_rresp(2'b00), .m_axi_rlast(rlast), .m_axi_rvalid(rvalid), .m_axi_rready(rready));

    // ------------------------------------------------------------ geheugenbrug: één opdracht tegelijk, 1 tot 8 woorden van 64 bits
    localparam RUST = 3'd0, NEEM = 3'd1, WACHT = 3'd2, STROOM = 3'd3, STROOM2 = 3'd4, MELD = 3'd5, BEELD = 3'd6, KAART = 3'd7;
    localparam AXI_R = 2'd0, AXI_W = 2'd1, LOS = 2'd2, SCH = 2'd3;
    reg  [2:0]   fase;
    reg  [1:0]   wie;
    reg          b_t, k1, k2;                                // b_t wisselt per opdracht en komt terug als hij klaar is
    reg          b_gel, b_luid;                              // de opdracht is een regel geluid
    reg  [11:0]  gel_i;
    wire         gel_v, gel_l;
    wire [511:0] gel_d;
    reg          b_we, b_log, log_v;                         // log_v: er moet nog een sectornummer in het logboek
    reg  [27:0]  log_lba;
    reg  [15:0]  log_i;
    wire         vuil_v;
    reg  [27:0]  b_a;                                        // adres / 8
    reg  [2:0]   b_n;                                        // aantal woorden - 1
    reg  [511:0] b_d;
    reg  [63:0]  b_be;
    reg          u_t;                                        // kant van het geheugen
    reg  [511:0] u_q;
    reg  [1:0]   i, laatste;
    reg          lane;
    wire         s_req, s_we;
    reg          s_klaar, s_geldig;
    wire [27:0]  s_lba;
    wire [2:0]   s_regel;
    wire [511:0] s_wd;
    // De hoogste 256 KB is de BIOS nog een keer (daar begint de processor); verder is er boven MB niets.
    wire         rom_alias = &addr[31:18];
    localparam integer AB = 20 + $clog2(MB);                 // adresbits van het werkgeheugen
    wire         leeg = !rom_alias && addr[31:AB] != 0;
    wire [30:0]  s_adres = SCHIJF + {s_lba[21:0], s_regel, 6'd0};
    wire         is_vga = addr[31:17] == 15'h0005;
    reg          v_req;
    reg  [16:2]  v_a;
    reg  [3:0]   v_be;
    reg  [31:0]  v_wd;
    wire         v_klaar;
    wire [31:0]  v_q;
    wire         vrij = fase == RUST;
    assign ar_ok = vrij && arvalid;
    assign aw_ok = vrij && !arvalid && awvalid;
    // kaarten: een rij van acht opdrachten, op volgorde. Schrijven loopt door terwijl de processor verder gaat, lezen wacht op alles ervoor.
    // Elke plaats heeft een wisselbit per kant (pt vol, gt klaar) die los de klokgrens over gaat; ongelijk = nog te doen. De gegevens staan dan al stil.
    (* ramstyle = "logic" *) reg [67:0] prij [0:7];           // {schrijven, poort, adres, be, gegevens}
    reg  [7:0]   pt, pt1, pt2, gt, gt1, gt2;
    reg  [2:0]   p_w, p_l, g_p;                              // volgende plaats, plaats van de leesactie, plaats aan de kant van de kaarten
    wire         m_pci = PCI != 0 && leeg;
    wire         io_pci = PCI != 0 && io && !inta && (addr[15:3] == 13'h019F || &addr[15:14]);
    reg          p_io;
    reg  [31:0]  p_rd_q;
    wire         p_vrij = gt2[p_w] == pt[p_w];
    wire         p_neem = vrij && !arvalid && !awvalid && p_vrij && valid && !inta && (io ? io_pci : m_pci);
    wire         gel_neem = vrij && !arvalid && !awvalid && !p_neem && !(m_nu && !m_pci) && !log_v && gel_v;
    wire         p_af = fase == KAART && gt2[p_l] == pt[p_l];             // het gelezen woord is er
    wire         iop_klaar = p_neem && io && write || p_af && p_io;
    assign d_ok = vrij && !arvalid && !awvalid && (!m_pci || p_vrij);
    assign w_ok = fase == NEEM;

    always @(posedge clk) begin
        m_resp <= 0; s_klaar <= 0;
        {k2, k1} <= {k1, u_t};
        {gt2, gt1} <= {gt1, gt};
        if (p_neem) begin prij[p_w] <= {write, io, io ? 16'd0 : addr[31:16], addr[15:2], be, dout}; p_io <= io; p_l <= p_w; pt[p_w] <= !pt[p_w]; p_w <= p_w + 3'd1; end
        if (!s_req) s_geldig <= 0;
        case (fase)
            RUST: begin
                i <= 0;
                if (arvalid) begin wie <= AXI_R; b_we <= 0; b_a <= {4'd0, araddr[26:4], 1'b0}; b_n <= {arlen[1:0], 1'b1}; laatste <= arlen[1:0]; b_t <= !b_t; fase <= WACHT; end
                else if (awvalid) begin wie <= AXI_W; b_we <= 1; b_a <= {4'd0, awaddr[26:4], 1'b0}; fase <= NEEM; end
                else if (p_neem) begin if (!write) fase <= KAART; end
                else if (m_nu && !m_pci) begin
                    wie <= LOS; b_we <= write; b_a <= rom_alias ? {11'd0, 2'b11, addr[17:3]} : {4'd0, addr[26:3]}; b_n <= 0; lane <= addr[2];
                    b_d[63:0] <= {2{dout}}; b_be[7:0] <= addr[2] ? {be, 4'd0} : {4'd0, be};
                    v_a <= addr[16:2]; v_be <= be; v_wd <= dout;
                    if (is_vga) begin v_req <= 1; fase <= BEELD; end
                    else if (leeg) begin m_din <= ~32'd0; m_resp <= !write; end
                    else begin b_t <= !b_t; fase <= WACHT; end
                end else if (log_v) begin
                    wie <= SCH; b_log <= 1; b_we <= 1; b_a <= LOGBOEK[30:3] + {12'd0, log_i}; b_n <= 0; b_d[63:0] <= {36'd0, log_lba}; b_be[7:0] <= 8'hFF; b_t <= !b_t; fase <= WACHT;
                    log_v <= 0; log_i <= log_i + 16'd1;
                end else if (gel_v) begin                    // = gel_neem
                    wie <= SCH; b_gel <= 1; b_luid <= gel_l; b_we <= 1; b_a <= RING[30:3] + {13'd0, gel_i, 3'd0}; b_n <= 7; b_d <= gel_d; b_be <= ~64'd0; b_t <= !b_t; fase <= WACHT;
                    gel_i <= gel_i + 12'd1;
                end else if (s_req && !s_klaar) begin
                    wie <= SCH; b_we <= s_we; b_a <= s_adres[30:3]; b_n <= 7; b_d <= s_wd; b_be <= ~64'd0; s_geldig <= 1; b_t <= !b_t; fase <= WACHT;
                end
            end
            NEEM: if (wvalid) begin
                b_d[128 * i +: 128] <= wdata; b_be[16 * i +: 16] <= wstrb; i <= i + 2'd1;
                if (wlast) begin b_n <= {i, 1'b1}; b_t <= !b_t; fase <= WACHT; end
            end
            WACHT: if (k2 == b_t) case (wie)
                AXI_R: begin i <= 0; fase <= STROOM; end
                AXI_W: begin bvalid <= 1; fase <= MELD; end
                LOS: begin m_din <= u_q[32 * lane +: 32]; m_resp <= !b_we; fase <= RUST; end
                default: begin s_klaar <= s_geldig && s_req && !b_log && !b_gel; b_log <= 0; b_gel <= 0; fase <= RUST; end
            endcase
            STROOM: begin rdata <= u_q[128 * i +: 128]; rvalid <= 1; rlast <= i == laatste; fase <= STROOM2; end
            STROOM2: if (rready) begin rvalid <= 0; i <= i + 2'd1; fase <= rlast ? RUST : STROOM; end
            MELD: if (bready) begin bvalid <= 0; fase <= RUST; end
            BEELD: if (v_klaar) begin
                v_req <= 0; m_din <= v_q; m_resp <= !b_we;
                if (b_we && v_a[16:15] == 2'b11) begin b_t <= !b_t; fase <= WACHT; end else fase <= RUST;
            end
            default: if (p_af) begin if (!p_io) begin m_din <= p_rd_q; m_resp <= 1; end fase <= RUST; end        // KAART
        endcase
        if (vuil_v) begin log_v <= 1; log_lba <= s_lba; end  // de volgende sector duurt veel langer dan het opschrijven
        if (!rst_n) begin log_v <= 0; log_i <= 0; b_log <= 0; b_gel <= 0; gel_i <= 0; fase <= RUST; v_req <= 0; rvalid <= 0; rlast <= 0; bvalid <= 0; b_t <= 0; k1 <= 0; k2 <= 0; s_geldig <= 0; pt <= 0; gt1 <= 0; gt2 <= 0; p_w <= 0; end
    end

    // kant van de kaarten; de voorste plaats van de rij en p_rd_q staan stil als de ander ze overneemt
    always @(posedge g_clk) begin
        {pt2, pt1} <= {pt1, pt};
        if (!b_req && pt2[g_p] != gt[g_p]) begin b_req <= 1; {bus_we, bus_io, bus_addr, bus_be, bus_wd} <= prij[g_p]; end
        if (b_req && b_ack) begin b_req <= 0; p_rd_q <= b_rd; gt[g_p] <= !gt[g_p]; g_p <= g_p + 3'd1; end
        if (g_rst) begin pt1 <= 0; pt2 <= 0; gt <= 0; g_p <= 0; b_req <= 0; end
    end

    // kant van het geheugen; b_* staat stil zolang de opdracht loopt
    reg          t1, t2, t3, u_loopt;
    reg  [2:0]   u_i;
    reg  [3:0]   u_r;
    assign g_be = b_be[8 * u_i +: 8];
    assign g_wd = b_d[64 * u_i +: 64];
    always @(posedge g_clk) begin
        {t3, t2, t1} <= {t2, t1, b_t};
        if (t2 != t3) begin g_req <= 1; g_we <= b_we; g_addr <= {b_a, 3'd0}; u_i <= 0; u_r <= 0; u_loopt <= 1; end
        if (g_req && g_gnt) begin u_i <= u_i + 3'd1; g_addr <= g_addr + 31'd8; if (u_i == b_n) g_req <= 0; end
        if (g_rv && u_loopt) begin u_q[64 * u_r[2:0] +: 64] <= g_rd; u_r <= u_r + 4'd1; end
        if (u_loopt && (g_we ? g_req && g_gnt && u_i == b_n : g_rv && u_r == b_n)) begin u_loopt <= 0; u_t <= t3; if (b_log) log_n <= log_n + 32'd1; if (b_gel) begin gel_n <= gel_n + 32'd1; if (b_luid) gel_luid <= gel_n + 32'd1; end end
        if (g_rst) begin t1 <= 0; t2 <= 0; t3 <= 0; g_req <= 0; u_loopt <= 0; u_t <= 0; log_n <= 0; gel_n <= 0; gel_luid <= 0; end
    end

    // toets naar de klok van de pc
    reg          tt, q1, q2, q3;
    reg  [7:0]   t_vast;
    always @(posedge g_clk) begin if (t_v) begin tt <= !tt; t_vast <= t_d; end if (g_rst) tt <= 0; end
    always @(posedge clk) begin {q3, q2, q1} <= {q2, q1, tt}; if (!rst_n) {q3, q2, q1} <= 0; end

    // ------------------------------------------------------------ poorten
    wire [15:0]  p;
    wire         p_rd, p_wr, i_rd, i_wr, i_32;
    wire [7:0]   p_wd, q_pic, q_pit, q_rtc, q_kb;
    wire [31:0]  i_wd, q_ide;
    wire [7:0]   q_vga;
    wire         c_ide = p[15:3] == 13'h003E || p == 16'h03F6;
    wire         c_pic1 = p[15:1] == 15'h0010, c_pic2 = p[15:1] == 15'h0050;
    wire         c_pit = p[15:2] == 14'h0010 || p == 16'h0061;
    wire         c_rtc = p[15:1] == 15'h0038;
    wire         c_60 = p == 16'h0060, c_64 = p == 16'h0064, c_92 = p == 16'h0092;
    wire         c_vga = p >= 16'h03B0 && p <= 16'h03DF;
    wire [7:0]   p_q = c_ide ? q_ide[7:0] : c_pic1 || c_pic2 ? q_pic : c_pit ? q_pit : c_rtc ? q_rtc : c_60 || c_64 || c_92 ? q_kb : c_vga ? q_vga : p == 16'h0402 ? 8'hE9 : c_gel ? q_gel : 8'hFF;
    wire         c_gel, irq5, irq7, irq10, spk;
    wire [7:0]   q_gel;
    iobus_adapter brug (.clk(clk), .reset_n(cpu_rst_n), .cpu_addr(addr), .cpu_be(be), .cpu_din(dout), .cpu_dout(io_din), .cpu_io_rd(valid && io && !inta && !io_pci && !write), .cpu_io_wr(valid && io && !inta && !io_pci && write),
        .cpu_io_ready(io_klaar), .io_address(p), .io_read(p_rd), .io_write(p_wr), .io_writedata(p_wd), .io_readdata(p_q),
        .ide_address(), .ide_read(i_rd), .ide_write(i_wr), .ide_writedata(i_wd), .ide_readdata(c_ide ? q_ide : ~32'd0), .ide_32(i_32), .direct_readdata(8'd0), .direct_handled(1'b0));
    always @(posedge clk) begin
        tekst_v <= p_wr && p == 16'h0402; tekst <= p_wd;
        if (p_wr && p == 16'h0080) post <= p_wd;
        if (!rst_n) post <= 0;
    end

    // interrupts, tijd
    reg  [27:0]  hz;
    reg  [15:0]  duur;
    always @(posedge clk) case (stand)
        2'd0: begin hz <= HZ; duur <= HZ / 31469; end
        2'd1: begin hz <= HZ1; duur <= HZ1 / 31469; end
        2'd2: begin hz <= HZ2; duur <= HZ2 / 31469; end
        default: begin hz <= HZ3; duur <= HZ3 / 31469; end
    endcase
    wire         irq0, irq1, irq8, irq14, i_do, i_done;
    wire [7:0]   i_vec;
    pic pic (.clk(clk), .rst_n(rst_n), .io_address(p[0]), .io_read(p_rd), .io_readdata(q_pic), .io_write(p_wr), .io_writedata(p_wd), .io_master_cs(c_pic1), .io_slave_cs(c_pic2),
        .interrupt_input({1'b0, irq14, 3'd0, irq10, 1'b0, irq8, irq7, 1'b0, irq5, 3'd0, irq1, irq0}), .interrupt_do(i_do), .interrupt_vector(i_vec), .interrupt_done(i_done));
    pic_inta_bridge bevestig (.clk(clk), .reset_n(cpu_rst_n), .pic_interrupt_do(i_do), .pic_interrupt_vector(i_vec), .pic_interrupt_done(i_done),
        .cpu_intr(intr), .cpu_inta(inta), .cpu_inta_din(inta_din), .cpu_inta_ready(inta_klaar));
    pit pit (.clk(clk), .rst_n(rst_n), .irq(irq0), .io_address({p[5], p[1:0]}), .io_read(p_rd && c_pit), .io_readdata(q_pit), .io_write(p_wr && c_pit), .io_writedata(p_wd), .speaker_out(spk), .clock_rate(hz));
    generate if (GELUID != 0) begin : gel
        geluid geluid (.clk(clk), .rst_n(rst_n), .a_clk(a_clk), .hz(hz), .p(p), .p_rd(p_rd), .p_wr(p_wr), .p_wd(p_wd), .mijn(c_gel), .q(q_gel), .irq5(irq5), .irq7(irq7), .irq10(irq10), .luidspreker(spk),
            .c_valid(co_v), .c_write(co_we), .c_addr(co_a), .c_data(co_wd), .c_mask(co_be), .c_ready(co_ok), .c_rv(co_rv), .c_rdata(co_rd), .r_v(gel_v), .r_luid(gel_l), .r_d(gel_d), .r_neem(gel_neem));
    end else begin : stil
        assign c_gel = 1'b0, q_gel = 8'hFF, irq5 = 1'b0, irq7 = 1'b0, irq10 = 1'b0, co_v = 1'b0, co_we = 1'b0, co_a = 32'd0, co_wd = 128'd0, co_be = 16'd0, gel_v = 1'b0, gel_l = 1'b0, gel_d = 512'd0;
    end endgenerate
    rtc #(.FPU_PRESENT(1'b1)) rtc (.clk(clk), .rst_n(rst_n), .irq(irq8), .io_address(p[0]), .io_read(p_rd && c_rtc), .io_readdata(q_rtc), .io_write(p_wr && c_rtc), .io_writedata(p_wd),
        .bootcfg(6'b000010), .ram_size(2'($clog2(MB) - 4)), .mgmt_address({1'b0, cm_a}), .mgmt_write(cm_w), .mgmt_writedata(cm_d), .clock_rate(hz));

    // De CMOS vullen voor de processor begint: tijd (vast), schijf type 47, 15 MB boven de eerste. De RTC zet zelf de geheugenmaat op 17/18, 30/31 en 34/35 (ram_size). De controlesom telt 10-2D.
    reg  [7:0]   cm_n;
    reg  [15:0]  cm_som;
    reg          cm_w;
    reg  [6:0]   cm_a;
    reg  [7:0]   cm_d, cm_v;
    wire         hd = sectoren != 0;
    always @* case (cm_n[6:0])
        7'h06: cm_v = 8'h02;                                 // dinsdag 1 januari 2024
        7'h07, 7'h08: cm_v = 8'h01;
        7'h09: cm_v = 8'h24;
        7'h0A: cm_v = 8'h26;
        7'h0B: cm_v = 8'h02;
        7'h0D, 7'h15: cm_v = 8'h80;
        7'h12: cm_v = hd ? 8'hF0 : 8'h00;
        7'h14: cm_v = 8'h06;
        7'h16: cm_v = 8'h02;
        7'h18, 7'h31: cm_v = 8'h3C;
        7'h19: cm_v = hd ? 8'h2F : 8'h00;
        7'h2E: cm_v = cm_som[15:8];
        7'h2F: cm_v = cm_som[7:0];
        7'h32, 7'h37: cm_v = 8'h20;
        7'h39: cm_v = 8'h02;
        default: cm_v = 8'h00;
    endcase
    always @(posedge clk) begin
        cm_w <= rst_n && !cm_n[7]; cm_a <= cm_n[6:0]; cm_d <= cm_v; klaar <= cm_n[7];
        if (!cm_n[7]) begin cm_n <= cm_n + 8'd1; if (cm_n >= 8'h10 && cm_n <= 8'h2D) cm_som <= cm_som + cm_v; end
        if (!rst_n) begin cm_n <= 0; cm_som <= 0; klaar <= 0; end
    end

    toetsenbord kb (.clk(clk), .rst_n(rst_n), .c60(c_60), .c64(c_64), .c92(c_92), .rd(p_rd), .wr(p_wr), .wd(p_wd), .q(q_kb), .t_v(q2 != q3), .t_d(t_vast), .irq(irq1), .a20(a20), .herstart(kb_herstart));

    wire         is_ide = i_rd || i_wr;                      // het gegevensregister gaat met 16 of 32 bits tegelijk
    ide_schijf ide (.clk(clk), .rst_n(rst_n), .a(is_ide ? 4'd0 : p[9] ? 4'd14 : {1'b0, p[2:0]}), .rd((p_rd || i_rd) && c_ide), .wr((p_wr || i_wr) && c_ide), .w32(is_ide && i_32),
        .wd(is_ide ? i_wd : {24'd0, p_wd}), .q(q_ide), .irq(irq14), .aanwezig(hd), .sectoren(sectoren), .cilinders(cilinders),
        .m_req(s_req), .m_we(s_we), .m_lba(s_lba), .m_regel(s_regel), .m_wd(s_wd), .m_klaar(s_klaar), .m_q(u_q), .vuil_v(vuil_v), .bezig());

    // ------------------------------------------------------------ VGA (pc/vga.sv); schrijven naar B8000-BFFFF gaat ook naar het geheugen buiten, daar leest de host de tekst
    vga vga (.duur(duur), .clk(clk), .rst_n(rst_n), .p(p), .rd(p_rd && c_vga), .wr(p_wr && c_vga), .wd(p_wd), .q(q_vga),
        .m_req(v_req), .m_we(b_we), .m_a(v_a), .m_be(v_be), .m_wd(v_wd), .m_klaar(v_klaar), .m_q(v_q), .scherm(scherm), .cursor(cursor), .tekst(vga_tekst),
        .g_clk(g_clk), .g_rst(g_rst), .g_stop(vb_stop), .b_req(vb_req), .b_addr(vb_addr), .b_wd(vb_wd), .b_gnt(vb_gnt), .zicht(vga_zicht), .breed(vga_breed), .hoog(vga_hoog), .beeld_n(vga_n));
endmodule
`default_nettype wire
