// tb_voodoo2_voor.sv - speelt schrijf- en leesacties uit +in=<bestand> ("W adres masker woord" of "R adres") door voodoo2_voor.sv en schrijft wat er naar de chip gaat in +uit.
`timescale 1ns/1ps
`default_nettype none
module tb_voodoo2_voor;
    reg clk = 0, rst_n = 0; always #10 clk = !clk;
    reg i_req = 0, i_we = 0; reg [23:0] i_addr = 0; reg [31:0] i_wd = 0; reg [3:0] i_be = 0; wire i_ready, i_rsp, o_req, o_we, rij_aan, halve_tegel, bezig;
    wire [31:0] i_rd, o_wd; wire [23:0] o_addr, rij_ptr; wire [3:0] o_be; reg o_ready = 0, o_rsp = 0; reg [31:0] o_rd = 0;
    voodoo2_voor dut (.clk(clk), .rst_n(rst_n), .init_aan(1'b1), .i_req(i_req), .i_ready(i_ready), .i_addr(i_addr), .i_wd(i_wd), .i_be(i_be), .i_we(i_we), .i_rsp(i_rsp), .i_rd(i_rd),
        .o_req(o_req), .o_ready(o_ready), .o_addr(o_addr), .o_wd(o_wd), .o_be(o_be), .o_we(o_we), .o_rsp(o_rsp), .o_rd(o_rd), .lijn(12'd77), .rij_aan(rij_aan), .rij_ptr(rij_ptr), .halve_tegel(halve_tegel), .bezig(bezig));
    integer f, u, zaad = 1, traag = 0, klok = 0, open = 0, dr = 0, eerste = 0; reg [8*200-1:0] naam; reg [7:0] op; reg [31:0] a, d, be;
    // de chip: af en toe bezet; elke opdracht krijgt een klok later antwoord, een leesactie geeft het adres terug
    always @(posedge clk) begin
        klok <= klok + 1; o_rsp <= 0; o_ready <= ($random(zaad) & 7) >= traag;
        if (o_req && o_ready) begin
            o_rsp <= 1; o_rd <= {8'hA5, o_addr}; if (o_we) $fwrite(u, "%06x %x %08x\n", o_addr, o_be, o_wd);
            if (o_we && o_addr[9:2] == 8'h40) begin dr <= dr + 1; if (eerste == 0) eerste <= klok; end
        end
    end
    initial begin
        if ($value$plusargs("traag=%d", traag)) ; if ($value$plusargs("zaad=%d", zaad)) ;
        if (!$value$plusargs("in=%s", naam)) $finish; f = $fopen(naam, "r"); if (!$value$plusargs("uit=%s", naam)) $finish; u = $fopen(naam, "w");
        repeat (5) @(posedge clk); rst_n <= 1; repeat (3) @(posedge clk);
        while ($fscanf(f, " %c %h %h %h", op, a, be, d) == 4) begin
            i_req <= 1; i_we <= op == "W"; i_addr <= a; i_be <= be; i_wd <= d; @(posedge clk); while (!i_ready) @(posedge clk);
            i_req <= 0;
            if (op == "R") begin @(posedge clk); while (!i_rsp) @(posedge clk); $fwrite(u, "lees %06x %08x\n", a[23:0], i_rd); end
            else if (($random(zaad) & 3) == 0) @(posedge clk);
        end
        while (bezig) @(posedge clk); repeat (5) @(posedge clk);
        $fwrite(u, "ptr %06x\n", rij_ptr); $display("driehoeken %0d klokken %0d", dr, klok - eerste); $finish;
    end
    initial begin repeat (20000000) @(posedge clk); $display("te lang"); $finish; end
endmodule
`default_nettype wire
