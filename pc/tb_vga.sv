// tb_vga.sv - pc/vga.sv los, met een lijst opdrachten van tests/vga_test.py (+in=bestand). Dezelfde lijst gaat naar QEMU.
// o poort waarde | i poort | b adres byte | l adres woord | r adres | L adres | f (een beeld tekenen). Antwoorden en beelden gaan naar +uit=bestand.
`timescale 1ns/1ps
`default_nettype none
module tb_vga;
    reg clk = 0, g_clk = 0, rst_n = 0, g_rst = 1, g_stop = 1;
    always #10 clk = !clk;
    always #5 g_clk = !g_clk;
    reg  [15:0] p = 0; reg rd = 0, wr = 0; reg [7:0] wd = 0; wire [7:0] q;
    reg  m_req = 0, m_we = 0; reg [16:2] m_a = 0; reg [3:0] m_be = 0; reg [31:0] m_wd = 0; wire m_klaar; wire [31:0] m_q;
    wire b_req; wire [31:0] b_addr, zicht; wire [63:0] b_wd; wire [10:0] breed, hoog;
    reg  [15:0] lfsr = 16'hBEEF;
    wire b_gnt = lfsr[2:0] != 0;
    vga v (.duur(16'd12), .clk(clk), .rst_n(rst_n), .p(p), .rd(rd), .wr(wr), .wd(wd), .q(q), .m_req(m_req), .m_we(m_we), .m_a(m_a), .m_be(m_be), .m_wd(m_wd), .m_klaar(m_klaar), .m_q(m_q),
        .scherm(), .cursor(), .tekst(), .g_clk(g_clk), .g_rst(g_rst), .g_stop(g_stop), .b_req(b_req), .b_addr(b_addr), .b_wd(b_wd), .b_gnt(b_gnt), .zicht(zicht), .breed(breed), .hoog(hoog), .beeld_n());
    reg  [63:0] kader [0:262143];
    integer buiten = 0;
    always @(posedge g_clk) begin
        lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
        if (b_req && b_gnt) begin if (b_addr[31:21] != 11'd8) buiten = buiten + 1; kader[b_addr[20:3]] <= b_wd; end
    end
    integer f, u, x, y; reg [31:0] a, d, oud; reg [7:0] c; reg [2047:0] naam;
    task mem(input we, input [31:0] adr, input [3:0] be, input [31:0] w); begin
        @(negedge clk); m_req = 1; m_we = we; m_a = adr[16:2]; m_be = be; m_wd = w; while (!m_klaar) @(negedge clk); m_req = 0;
    end endtask
    initial for (x = 0; x < 65536; x = x + 1) begin v.vlak[0].ram.mem[x] = 0; v.vlak[1].ram.mem[x] = 0; v.vlak[2].ram.mem[x] = 0; v.vlak[3].ram.mem[x] = 0; end   // zoals QEMU
    initial begin
        void'($value$plusargs("in=%s", naam)); f = $fopen(naam, "r"); void'($value$plusargs("uit=%s", naam)); u = $fopen(naam, "wb");
        #200 rst_n = 1; g_rst = 0; #200;
        while ($fscanf(f, " %c", c) == 1) case (c)
            "o": begin void'($fscanf(f, "%h %h", a, d)); @(negedge clk); p = a[15:0]; wd = d[7:0]; wr = 1; @(negedge clk); wr = 0; end
            "i": begin void'($fscanf(f, "%h", a)); @(negedge clk); p = a[15:0]; @(negedge clk); @(negedge clk); $fwrite(u, "%h\n", q); rd = 1; @(negedge clk); rd = 0; end
            "b": begin void'($fscanf(f, "%h %h", a, d)); mem(1, a, 4'd1 << a[1:0], {4{d[7:0]}}); end
            "l": begin void'($fscanf(f, "%h %h", a, d)); mem(1, a, 4'hF, d); end
            "r": begin void'($fscanf(f, "%h", a)); mem(0, a, 4'd1 << a[1:0], 0); $fwrite(u, "%h\n", m_q[8 * a[1:0] +: 8]); end
            "L": begin void'($fscanf(f, "%h", a)); mem(0, a, 4'hF, 0); $fwrite(u, "%h\n", m_q); end
            "f": begin
                #40000; oud = zicht; g_stop = 0; #100 while (zicht == oud) @(negedge g_clk);
                g_stop = 1; $fwrite(u, "BEELD %0d %0d %0t\n", breed, hoog, $time);
                for (y = 0; y < hoog; y = y + 1) begin for (x = 0; x < breed; x = x + 1) $fwrite(u, "%h", kader[{zicht[20], y[8:0], x[9:2]}][63 - 16 * x[1:0] -: 16]); $fwrite(u, "\n"); end
            end
        endcase
        $fwrite(u, "EINDE %0d\n", buiten); $fclose(u); $finish;
    end
endmodule
`default_nettype wire
