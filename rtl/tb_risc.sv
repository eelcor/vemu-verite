// tb_risc.sv - testbank voor verite_chip: schrijft hetzelfde logboek als "vemu --commit".
// +dir=map  +start=adres  +traag=procent kans op wachten (geheugen, FIFO, engine)  +zaad=n  +max=instructies
// +geheugen=0: antwoord na één cyclus of later (+traag); 1: blok-RAM (3 cycli); 2: SDRAM. +icache=1: instructiecache aan, ook met ICacheOff
// +leeg=1: de host haalt de uitvoer-FIFO meteen leeg (vemu --uitvoer)
// +eerlijk=1: Flag meldt PixelBusy zoals op de chip; anders wacht het lezen van Flag tot de engines stil zijn
`timescale 1ns/1ps
module tb_risc;
    reg clk = 0, rst = 1;
    always #5 clk = !clk;
    reg [1023:0] dir;
    reg [2047:0] naam;
    integer i;
    integer traag, zaad, f, r, max, nstroom, eerlijk, soort, icache, leeg;
    reg [31:0] start;
    reg [63:0] mem [0:524287];                               // +geheugen=0
    reg [63:0] rom [0:16383];
    reg [31:0] stroom [0:1048575];
    integer pstroom = 0, uitgegeven = 0, stil = 0, cycli = 0;

    wire m_req, m_we, rom_req, mem_rust, eng_valid, halted, fill_idle, illegal, d_issue, gw_even, gw_odd;
    wire [31:0] m_addr, gw_deven, gw_dodd, drawctl, eng_insn, eng_a0, eng_a1, eng_b0, eng_b1, d_pc, d_insn;
    wire [7:0] m_be;
    wire [63:0] m_wdata;
    wire [16:0] rom_addr;
    wire [5:0] gw_row, fin_cnt;
    wire [2:0] eng_beat;
    wire [3:0] fout_cnt;
    wire [23:0] halt_cause;
    reg rom_ack = 0, fin_push = 0, t_gnt = 0, t_rv = 0;
    reg [31:0] fin_din = 0;
    reg [63:0] rom_data = 0, t_rdata = 0;
    // de drie soorten geheugen
    wire b_gnt, b_rv, s_gnt, s_rv, ras_n, cas_n, we_n, ba, dq_oe;
    wire [63:0] b_rdata, s_rdata, dq_o, dq_i;
    wire [10:0] ma;
    wire [7:0]  dqm;
    wire        m_gnt = soort == 0 ? t_gnt : soort == 1 ? b_gnt : s_gnt;
    wire        m_rv = soort == 0 ? t_rv : soort == 1 ? b_rv : s_rv;
    wire [63:0] m_rdata = soort == 0 ? t_rdata : soort == 1 ? b_rdata : s_rdata;
    vrt_blokram blokram (.clk(clk), .rst(rst), .m_req(m_req && soort == 1), .m_we(m_we), .m_addr(m_addr), .m_be(m_be), .m_wdata(m_wdata),
        .m_gnt(b_gnt), .m_rv(b_rv), .m_rdata(b_rdata));
    vrt_sdram sdram (.clk(clk), .rst(rst), .m_req(m_req && soort == 2), .m_we(m_we), .m_addr(m_addr), .m_be(m_be), .m_wdata(m_wdata),
        .m_gnt(s_gnt), .m_rv(s_rv), .m_rdata(s_rdata), .ras_n(ras_n), .cas_n(cas_n), .we_n(we_n), .ba(ba), .ma(ma), .dqm(dqm), .dq_oe(dq_oe), .dq_o(dq_o), .dq_i(dq_i));
    sdram_model chips (.clk(clk), .ras_n(ras_n), .cas_n(cas_n), .we_n(we_n), .ba(ba), .ma(ma), .dqm(dqm), .dq_oe(dq_oe), .dq_o(dq_o), .dq_i(dq_i));

    wire        x_req;
    verite_chip chip (
        .clk(clk), .rst(rst), .run(uitgegeven < max), .kern_rst(1'b0), .flag_wacht(eerlijk == 0),
        .icache_toch(icache != 0), .stap(1'b0), .zet_v(1'b0), .zet_d(32'd0), .stap_open(), .zet_ok(), .x_req(x_req), .x_we(), .x_a(), .x_wd(), .x_ack(x_req), .x_q(32'd0),
        .mem_req(m_req), .mem_we(m_we), .mem_addr(m_addr), .mem_be(m_be), .mem_wdata(m_wdata), .mem_gnt(m_gnt), .mem_rv(m_rv), .mem_rdata(m_rdata),
        .rom_req(rom_req), .rom_addr(rom_addr), .rom_ack(rom_ack), .rom_data(rom_data), .vreemd(1'b0), .mem_rust(mem_rust),
        .fin_push(fin_push && !rst), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop({1'b0, leeg != 0 && fout_cnt != 0}), .fout_q0(), .fout_cnt(fout_cnt),   // zonder +leeg leest de host niets, net als vemu
        .sysstatus(4'b0), .clr_signal(1'b0), .halted(halted), .halt_cause(halt_cause), .illegal(illegal),
        .gw_even(gw_even), .gw_odd(gw_odd), .gw_row(gw_row), .gw_deven(gw_deven), .gw_dodd(gw_dodd), .drawctl(drawctl),
        .eng_valid(eng_valid), .eng_insn(eng_insn), .eng_beat(eng_beat), .eng_a0(eng_a0), .eng_a1(eng_a1), .eng_b0(eng_b0), .eng_b1(eng_b1),
        .fill_idle(fill_idle), .pe_idle(),
        .d_issue(d_issue), .d_pc(d_pc), .d_insn(d_insn));

    function wacht(input integer p); wacht = ($urandom(zaad) % 100) < p; endfunction
    // geheugen 0: neemt aan als t_gnt hoog is en antwoordt op volgorde, na één cyclus of later bij +traag
    reg [63:0] rijd [0:63];
    integer rr = 0, rw = 0, k, kb;
    reg [63:0] w;
    wire       in_mem = m_addr[31:22] == 0;
    reg        rom_open = 0, rom_fout = 0;                  // een tweede aanvraag terwijl de vorige nog loopt mag niet: dan komt er onzin terug
    always @(posedge clk) begin
        t_gnt <= !wacht(traag) && rw - rr < 40;
        if (soort == 0 && m_req && m_gnt) begin
            if (m_we) begin for (k = 0; k < 8; k = k + 1) if (m_be[k] && in_mem) mem[m_addr[21:3]][8 * k +: 8] = m_wdata[8 * k +: 8]; end
            else begin rijd[rw % 64] = in_mem ? mem[m_addr[21:3]] : 64'd0; rw = rw + 1; end
        end
        t_rv <= 0;
        if (rr != rw && !wacht(traag)) begin t_rv <= 1; t_rdata <= rijd[rr % 64]; rr = rr + 1; end
        // ROM
        rom_ack <= 0;
        if (rom_req && rom_open) begin rom_fout <= 1; $display("ROM-fout: aanvraag terwijl de vorige nog loopt"); end
        if (rom_req || rom_open) begin
            if (wacht(traag)) rom_open <= 1; else begin rom_open <= 0; rom_ack <= 1; rom_data <= rom_fout ? 64'hX : rom[rom_addr[16:3]]; end
        end
    end

    // logboek van schrijfacties: van de kern als hij ze uitgeeft, van de engines als de verdeler ze aanneemt
    // de kleurpijplijn voegt schrijfacties samen, dus daar telt wat hij per pixel in zijn woordbuffers zet: W = kleur, D = Z
    // schaduw = het geheugen zoals het volgens het logboek hoort te zijn; aan het eind moet het echte geheugen daaraan gelijk zijn
    reg  [63:0] schaduw [0:524287];
    integer     anders, eerste;
    reg  [63:0] echt;
    task zet_byte(input [31:0] a, input [7:0] b); if (a[31:22] == 0) schaduw[a[21:3]][8 * (7 - a[2:0]) +: 8] = b; endtask
    wire        kp_w = chip.pixel.pijp.m4_v, kp_d = chip.pixel.pijp.z_schr;
    wire [31:0] kp_wa = {chip.pixel.pijp.doel.tag[chip.pixel.pijp.m4[11:9]], 3'b0}, kp_da = {chip.pixel.pijp.zet.tag[chip.pixel.pijp.q_zn], 3'b0};
    wire        e_log = chip.e_gnt && chip.e_we && !(chip.p_gnt && chip.p_veel), k_log = chip.k_req && chip.k_we && !chip.k_mio;
    integer     kl;                                          // eigen teller: een taak aanroepen kan een ander blok ertussen laten
    always @(posedge clk) begin
        if (k_log) for (kl = 0; kl < 8; kl = kl + 1)
            if (chip.k_be[7 - kl]) begin
                $fwrite(f, "B %08x %02x\n", {chip.k_addr[31:3], 3'b0} + kl, chip.k_wdata[8 * (7 - kl) +: 8]);
                zet_byte({chip.k_addr[31:3], 3'b0} + kl, chip.k_wdata[8 * (7 - kl) +: 8]);
            end
        if (kp_w) for (kl = 0; kl < 8; kl = kl + 1) if (chip.pixel.pijp.uitb[7 - kl]) begin
            $fwrite(f, "W %08x %02x\n", kp_wa + kl, chip.pixel.pijp.uitd[8 * (7 - kl) +: 8]); zet_byte(kp_wa + kl, chip.pixel.pijp.uitd[8 * (7 - kl) +: 8]);
        end
        if (kp_d) for (kl = 0; kl < 2; kl = kl + 1) begin
            $fwrite(f, "D %08x %02x\n", kp_da + {chip.pixel.pijp.q_za[2:1], 1'b0} + kl, chip.pixel.pijp.z[8 * (1 - kl) +: 8]);
            zet_byte(kp_da + {chip.pixel.pijp.q_za[2:1], 1'b0} + kl, chip.pixel.pijp.z[8 * (1 - kl) +: 8]);
        end
        if (e_log) for (kl = 0; kl < 8; kl = kl + 1) begin          // bij een draw naar links staan de pixels andersom in het logboek
            kb = (chip.p_gnt && chip.pixel.kp_rust && chip.pixel.o_links) ? kl ^ (8 - (1 << chip.pixel.o_lb)) : kl;
            if (chip.e_be[7 - kb]) begin
                $fwrite(f, "%s %08x %02x\n", chip.f_gnt ? "V" : "W", {chip.e_addr[31:3], 3'b0} + kb, chip.e_wdata[8 * (7 - kb) +: 8]);
                zet_byte({chip.e_addr[31:3], 3'b0} + kb, chip.e_wdata[8 * (7 - kb) +: 8]);
            end
        end
        // toestand van de Pixel Engine schrijven via het geheugenbeeld telt als store
        if (chip.k_mio && chip.k_we) for (kl = 0; kl < 8; kl = kl + 1)
            if (chip.k_be[7 - kl]) $fwrite(f, "B %08x %02x\n", {chip.k_addr[31:3], 3'b0} + kl, chip.k_wdata[8 * (7 - kl) +: 8]);
        // bus en FIFO: de host vult bij
        fin_push <= 0;
        if (!rst && pstroom < nstroom && fin_cnt < 30 && !wacht(traag > 60 ? 90 : traag + traag / 2)) begin
            fin_push <= 1; fin_din <= stroom[pstroom]; pstroom <= pstroom + 1;
        end
    end

    // logboek
    wire naar_reg = chip.kern.commit && chip.kern.w_we && !chip.kern.w_d[7];
    always @(posedge clk) if (!rst) begin
        cycli <= cycli + 1;
        if (d_issue) begin
            $fwrite(f, "P %08x %08x\n", d_pc, d_insn);
            uitgegeven <= uitgegeven + 1; stil <= 0;
        end else stil <= (chip.fill.maak || e_log || !mem_rust || !chip.pixel.kp_rust || chip.pixel.tri_druk || chip.pixel.st != 0) ? 0 : stil + 1;
        if (gw_even) $fwrite(f, "R %02x %08x\n", {1'b1, gw_row, 1'b0}, gw_deven);
        if (gw_odd)  $fwrite(f, "R %02x %08x\n", {1'b1, gw_row, 1'b1}, gw_dodd);
        if (naar_reg && (chip.kern.w_d == 35 || chip.kern.w_d == 37 || chip.kern.w_d == 39 || chip.kern.w_d == 40 || chip.kern.w_d == 47)) $fwrite(f, "R %02x %08x\n", chip.kern.w_d, chip.kern.w_u0);
        if (chip.fout_push) $fwrite(f, "O %08x\n", chip.fout_data);
        if (eng_valid) $fwrite(f, "E %08x %0d %08x %08x %08x %08x\n", eng_insn, eng_beat, eng_a0, eng_a1, eng_b0, eng_b1);
        if ((halted && stil > 40 + 20 * traag) || stil > 400 + 40 * traag) begin
            $fwrite(f, "Z %04x %02x %02x %08x %04x %08x %08x %08x\n", chip.kern.seg, chip.kern.clip, chip.kern.scale, chip.kern.seed, chip.kern.seedidx, chip.kern.flag, chip.kern.drawctl, chip.kern.riscintr);
            $display("klaar: %0d instructies, %0d cycli, halt=%0d oorzaak=%0x, stroom %0d van %0d", uitgegeven, cycli - stil, halted, halt_cause, pstroom - fin_cnt, nstroom);
            if (soort == 2) $display("SDRAM: %0d fouten", chips.fouten);
            anders = 0; eerste = 0;
            for (i = 0; i < 524288; i = i + 1) begin
                echt = soort == 0 ? mem[i] : soort == 1 ? blokram.mem[i] : chips.mem[i];
                if (echt !== schaduw[i]) begin if (anders == 0) eerste = i; anders = anders + 1; end
            end
            $display("geheugen: %0d woorden anders, eerste %06x", anders, eerste * 8);
            $fclose(f);
            $finish;
        end
    end

    initial begin
        if (!$value$plusargs("dir=%s", dir)) $finish;
        if (!$value$plusargs("start=%h", start)) start = 32'hFFFFFFF0;
        if (!$value$plusargs("traag=%d", traag)) traag = 0;
        if (!$value$plusargs("zaad=%d", zaad)) zaad = 1;
        if (!$value$plusargs("max=%d", max)) max = 1 << 30;
        if (!$value$plusargs("stroom=%d", nstroom)) nstroom = 0;
        if (!$value$plusargs("eerlijk=%d", eerlijk)) eerlijk = 0;
        if (!$value$plusargs("geheugen=%d", soort)) soort = 0;
        if (!$value$plusargs("icache=%d", icache)) icache = 0;
        if (!$value$plusargs("leeg=%d", leeg)) leeg = 0;
        if (soort == 0) for (i = 0; i < 524288; i = i + 1) mem[i] = 0;
        if (soort == 1) for (i = 0; i < 524288; i = i + 1) blokram.mem[i] = 0;
        if (soort == 2) for (i = 0; i < 524288; i = i + 1) chips.mem[i] = 0;
        for (i = 0; i < 16384; i = i + 1) rom[i] = ~64'd0;
        $sformat(naam, "%0s/mem.hex", dir);
        for (i = 0; i < 524288; i = i + 1) schaduw[i] = 0;
        $readmemh(naam, schaduw);
        if (soort == 0) $readmemh(naam, mem);
        if (soort == 1) $readmemh(naam, blokram.mem);
        if (soort == 2) $readmemh(naam, chips.mem);
        $sformat(naam, "%0s/rom.hex", dir); $readmemh(naam, rom);
        if (nstroom > 0) begin $sformat(naam, "%0s/stroom.hex", dir); $readmemh(naam, stroom, 0, nstroom - 1); end
        $sformat(naam, "%0s/rtl.log", dir); f = $fopen(naam, "w");
        repeat (4) @(posedge clk);
        @(negedge clk) begin rst = 0; force chip.kern.npc = start; end
        #1 release chip.kern.npc;
    end
endmodule
