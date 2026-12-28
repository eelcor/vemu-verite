// tb_klok.sv - toetst klokkies.sv: wisselen op willekeurige momenten, geen puls of pauze korter dan de halve slag van de snelste klok, en daarna de juiste klok.
`timescale 1ps/1ps
`default_nettype none
module tb_klok;
    reg  [3:0]  in = 0;
    reg  [1:0]  kies = 0;
    wire        uit;
    always #8772 in[0] = !in[0];                             // 57 MHz
    always #7895 in[1] = !in[1];
    always #7018 in[2] = !in[2];
    always #6579 in[3] = !in[3];
    klokkies k (.in(in), .kies(kies), .uit(uit));
    integer     half [0:3], n = 0, kort = 0, fout = 0, i, zaad = 7;
    time        t = 0;
    initial begin half[0] = 8772; half[1] = 7895; half[2] = 7018; half[3] = 6579; end
    always @(uit) begin if (n > 0 && $time - t < 6579) kort = kort + 1; t = $time; n = n + 1; end
    initial begin
        #200000;
        for (i = 0; i < 400; i = i + 1) begin
            kies = $random(zaad); #(300000 + ($random(zaad) & 32'h3FFF));
            n = 0; #(half[kies] * 200);
            if (n < 199 || n > 201) fout = fout + 1;
        end
        $display("KLOK %0d te kort, %0d verkeerd van %0d", kort, fout, i); $finish;
    end
endmodule
`default_nettype wire
