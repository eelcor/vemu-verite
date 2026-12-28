// tb_host.sv - vrt_host met de Vérité, zonder processor (Icarus). Speelt +bus=bestand af: regels "W|R soort adres be data" (hex);
// bij R moet het gelezen woord, gemaskeerd met be, gelijk zijn. +mem=bestand: geheugen na afloop, eerste 64 KB.
`timescale 1ns/1ps
module tb_host #(parameter W = 13, RIJ = 0, GEDULD = 8);
    reg clk = 0, rst = 1, vs = 0, b_req = 0, b_we = 0, b_io = 0;
    reg [31:0] adr = 0, b_wd = 0, d;
    reg [3:0]  b_be = 0;
    always #5 clk = !clk;
    wire        b_ack, c_rst, c_run, c_vers, fin_push, fout_pop, ch, pi, fi, rust, di, h_req, h_we, c_req, c_we, m_rv, rom_req;
    wire [31:0] b_rd, fin_din, fq, h_addr, c_addr, fb;
    wire [3:0]  fout_cnt, ss;
    wire [5:0]  fin_cnt;
    wire [7:0]  h_be, c_be;
    wire [63:0] h_wd, c_wd, m_rd;
    reg         rom_ack;
    reg  [2:0]  van;
    wire        zet_v, zet_ok, stap, stap_open, x_req, x_we, x_ack;
    wire [31:0] zet_d, d_pc, d_insn, x_wd, x_q;
    wire [9:3]  x_a;
    vrt_host #(.RIJ(RIJ), .GEDULD(GEDULD)) host (.clk(clk), .rst(rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(adr[31:2]), .b_be(b_be), .b_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd),
        .c_rst(c_rst), .c_run(c_run), .c_vers(c_vers), .fin_push(fin_push), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop(fout_pop), .fout_q0(fq), .fout_cnt(fout_cnt), .sysstatus(ss),
        .halted(ch), .pe_idle(pi), .fill_idle(fi), .mem_rust(rust), .d_issue(di),
        .zet_v(zet_v), .zet_d(zet_d), .zet_ok(zet_ok), .stap(stap), .stap_open(stap_open), .d_pc(d_pc), .d_insn(d_insn),
        .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q), .stop(1'b0), .stap_b(), .breed(), .hoog(), .fmt(), .beeld_n(), .eigen(),
        .m_req(h_req), .m_we(h_we), .m_addr(h_addr), .m_be(h_be), .m_wdata(h_wd), .m_gnt(h_req), .m_rv(m_rv && van[2]), .m_rdata(m_rd), .vsync(vs), .zicht(fb));
    verite_chip #(.RESET_PC(32'h100)) chip (.clk(clk), .rst(c_rst), .run(c_run), .kern_rst(c_vers), .flag_wacht(1'b0), .icache_toch(1'b1), .stap(stap), .zet_v(zet_v), .zet_d(zet_d), .stap_open(stap_open), .zet_ok(zet_ok), .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q),
        .mem_req(c_req), .mem_we(c_we), .mem_addr(c_addr), .mem_be(c_be), .mem_wdata(c_wd), .mem_gnt(!h_req), .mem_rv(m_rv && !van[2]), .mem_rdata(m_rd),
        .rom_req(rom_req), .rom_addr(), .rom_ack(rom_ack), .rom_data(~64'd0), .vreemd(h_req && h_we), .mem_rust(rust),
        .fin_push(fin_push), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop({1'b0, fout_pop}), .fout_q0(fq), .fout_cnt(fout_cnt), .sysstatus(ss), .clr_signal(1'b0),
        .halted(ch), .illegal(), .halt_cause(), .gw_even(), .gw_odd(), .gw_row(), .gw_deven(), .gw_dodd(), .drawctl(), .eng_valid(), .eng_insn(), .eng_beat(),
        .eng_a0(), .eng_a1(), .eng_b0(), .eng_b1(), .fill_idle(fi), .pe_idle(pi), .d_issue(di), .d_pc(d_pc), .d_insn(d_insn));
    vrt_blokram #(.W(W), .LAT(3)) ram (.clk(clk), .rst(rst), .m_req(h_req || c_req), .m_we(h_req ? h_we : c_we), .m_addr(h_req ? h_addr : c_addr), .m_be(h_req ? h_be : c_be),
        .m_wdata(h_req ? h_wd : c_wd), .m_gnt(), .m_rv(m_rv), .m_rdata(m_rd));
    always @(posedge clk) begin rom_ack <= rom_req; van <= {van[1:0], h_req}; end
    reg [1023:0] naam;
    reg [7:0] rw, soort;
    reg [31:0] m;
    integer f, k, n = 0, fout = 0;
    initial begin
        for (k = 0; k < (1 << W); k = k + 1) ram.mem[k] = 0;
        if (!$value$plusargs("bus=%s", naam)) $finish;
        f = $fopen(naam, "r"); #100 @(negedge clk) rst = 0;
        while ($fscanf(f, " %c %c %h %h %h", rw, soort, adr, b_be, b_wd) == 5) begin
            d = b_wd; m = {{8{b_be[3]}}, {8{b_be[2]}}, {8{b_be[1]}}, {8{b_be[0]}}};
            if (rw == "V") begin vs = 1; @(negedge clk) vs = 0; end
            else if (rw == "S") repeat (b_wd) @(negedge clk);     // wachten
            else begin
                b_we = rw == "W"; b_io = soort == "I"; b_req = 1;
                k = 0; while (!b_ack && k < 5000) begin @(negedge clk); k = k + 1; end
                if (!b_ack) begin $display("geen antwoord op %h", adr); fout = fout + 1; end
                if (rw == "R" && (b_rd & m) !== (d & m)) begin $display("%s %h: gelezen %h, verwacht %h (be %h)", soort, adr, b_rd, d, b_be); fout = fout + 1; end
                @(negedge clk) b_req = 0; @(negedge clk);
            end
            n = n + 1;
        end
        $display("%0d opdrachten, %0d fout, zicht %h", n, fout, fb);
        if ($value$plusargs("mem=%s", naam)) $writememh(naam, ram.mem);
        $finish;
    end
endmodule
