// tb_voodoo.sv - de Voodoo met zijn PCI-kant, zonder processor (Verilator 5). Speelt +bus=<bestand> af, een opdracht per regel, alles hex:
//   W|R M|I <adres> <bytes> <woord>   schrijven, of lezen; gelezen woorden komen onder elkaar in +uit=<bestand>
//   S M <adres> <masker> <waarde>     lees tot (woord & masker) = waarde
//   Z M 0 0 <n>                       wacht tot het beeld n keer gewisseld is
// Aan het eind gaan de 8 MB (met VOODOO2: 16 MB) geheugen naar +mem=<bestand> en de stand van het beeld naar het scherm. +half=ps is de halve klok van de Voodoo.
`timescale 1ns/1ps
`default_nettype none
module tb_voodoo;
    bit clk, v_clk, rst = 1; real half = 9.7;
    always #5 clk = !clk;
    always #(half) v_clk = !v_clk;
    logic        b_req = 0, b_we = 0, b_io = 0; logic [31:2] b_addr = 0; logic [3:0] b_be = 0; logic [31:0] b_wd = 0;
    wire         stop = 0; wire onrust, b_ack, mijn, m_req, m_we, aan; wire [7:0] straal_n; wire [31:0] b_rd, m_addr, zicht; wire [7:0] m_be, beeld_n; wire [63:0] m_wdata; wire [15:0] stap_b; wire [10:0] breed, hoog;
`ifdef VOODOO2
    localparam int AB = 24;                                  // 16 MB: ook texturen voor de tweede eenheid
`else
    localparam int AB = 23;
`endif
    localparam int L = 24;                                   // klokken tot het antwoord, zoals het DDR4 van de kaart
    logic [63:0] mem [0:(1 << AB - 3) - 1]; logic [L-1:0] rv = 0; logic [63:0] rd [0:L-1]; logic m_gnt = 0; longint lees = 0, schrijf = 0, wacht = 0, tel = 0;
    wire [31:0] m_bezig, m_wacht, m_woord; wire [15:0] rij_n;
    wire gam_we; wire [5:0] gam_a; wire [23:0] gam_d; logic [23:0] gt [0:63];
    always @(posedge clk) if (gam_we) gt[gam_a] <= gam_d;
    wire k_v = 0, k_pop, k_aan; wire [31:0] k_d = 0;
    voodoo #(.BEELD(200_000), .ALLEEN(1)) dut (.*, .m_rv(rv[L-1]), .m_rdata(rd[L-1]));
    always @(posedge clk) begin
        tel <= tel + 1; m_gnt <= tel[4:0] != 0;              // af en toe bezet
        rv <= {rv[L-2:0], m_req && m_gnt && !m_we}; rd[0] <= mem[m_addr[AB-1:3]];
        for (int i = 1; i < L; i++) rd[i] <= rd[i-1];
        if (m_req && m_gnt) begin if (m_we) schrijf <= schrijf + 1; else lees <= lees + 1; end
        if (m_req && !m_gnt) wacht <= wacht + 1;
        if (m_req && m_gnt && m_we) for (int i = 0; i < 8; i++) if (m_be[i]) mem[m_addr[AB-1:3]][8*i +: 8] <= m_wdata[8*i +: 8];
    end
    longint t0; int f, u, n; string op, soort, naam; logic [31:0] a, d, be;
    task bus(input bit we, input bit io, input [31:0] a, input [3:0] e, input [31:0] d);
        b_req <= 1; b_we <= we; b_io <= io; b_addr <= a[31:2]; b_be <= e; b_wd <= d;
        do @(posedge clk); while (!b_ack);
        b_req <= 0; @(posedge clk);
    endtask
    initial begin
        void'($value$plusargs("half=%f", half));
        for (int i = 0; i < 1 << AB - 3; i++) mem[i] = 64'hF81F_F81F_F81F_F81F;     // paars: hier heeft niemand geschreven
        repeat (20) @(posedge clk); rst <= 0; repeat (20) @(posedge clk);
        if (!$value$plusargs("bus=%s", naam)) $fatal(1, "geen +bus"); f = $fopen(naam, "r");
        if (!$value$plusargs("uit=%s", naam)) $fatal(1, "geen +uit"); u = $fopen(naam, "w");
        while ($fscanf(f, "%s %s %h %h %h", op, soort, a, be, d) == 5) case (op)
            "W": bus(1, soort == "I", a, be[3:0], d);
            "R": begin bus(0, soort == "I", a, be[3:0], d); $fwrite(u, "%08x\n", b_rd); end
            "S": begin t0 = tel; do begin bus(0, 0, a, 15, 0); if (tel - t0 > 20000000) $fatal(1, "status blijft %08x", b_rd); end while ((b_rd & be) != d); end
            "Z": begin n = 0; while (beeld_n < d[7:0]) begin @(posedge clk); n++; if (n > 5000000) $fatal(1, "geen beeldwissel"); end end
            default: $fatal(1, "onbekend: %s", op);
        endcase
        repeat (500) @(posedge clk);
        if ($value$plusargs("gam=%s", naam)) begin repeat (4000) @(posedge clk); $writememh(naam, gt); end
        if ($value$plusargs("mem=%s", naam)) $writememh(naam, mem);
        $display("beeld zicht %0h stap %0d breed %0d hoog %0d wissels %0d aan %0d", zicht, stap_b, breed, hoog, beeld_n, aan);
        $display("klokken %0d, 64-bits woorden gelezen %0d geschreven %0d, gewacht %0d", tel, lees, schrijf, wacht);
        $display("Voodoo bezig %0d, bus wacht %0d, woorden %0d", m_bezig, m_wacht, m_woord);
        $fclose(u); $finish;
    end
endmodule
`default_nettype wire
