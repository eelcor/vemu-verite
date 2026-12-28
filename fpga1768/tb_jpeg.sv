// tb_jpeg.sv - de JPEG-encoder met een eenvoudig geheugen: +ram=hex +n=woorden +q=hex (128) +nx +ny +stap +traag=0..7 [+hort=cycli] +uit=bestand [+gam=hex (64) [+gamuit]]
`timescale 1ns/1ps
module tb_jpeg;
    reg clk = 0, rst = 1, start = 0, q_we = 0;
    always #5 clk = !clk;
    reg  [63:0] ram [0:131071];
    reg  [31:0] q [0:127];
    reg  [6:0] q_a; reg [16:0] q_d;
    reg  [1023:0] naam;
    integer n, nx, ny, stap, traag, i, f, cycli = 0, hort = 0, vast = 0, wacht = 0;
    wire bezig, vol, req, we; wire [31:0] lengte, adr; wire [63:0] wd;
    reg  vrij = 0, toe = 0; wire gnt = vrij && (hort == 0 || !we || toe); reg [4:0] v = 0; reg [63:0] d [0:4];
    reg  gam_we = 0, gam = 0; reg [5:0] gam_a; reg [23:0] gam_d; reg [23:0] gt [0:63];
    jpeg_enc enc (.clk(clk), .rst(rst), .gam_we(gam_we), .gam_a(gam_a), .gam_d(gam_d), .gam(gam), .q_we(q_we), .q_a(q_a), .q_d(q_d), .start(start), .bron(32'd0), .doel(32'h80000), .stap_i(stap[15:0]), .nx_i(nx[7:0]), .ny_i(ny[7:0]),
        .bezig(bezig), .vol(vol), .lengte(lengte), .m_req(req), .m_we(we), .m_addr(adr), .m_wdata(wd), .m_gnt(gnt), .m_rv(v[4]), .m_rdata(d[4]));
    always @(posedge clk) begin
        v <= {v[3:0], req && gnt && !we}; d[0] <= ram[adr[19:3]]; for (i = 1; i < 5; i = i + 1) d[i] <= d[i - 1];
        if (req && gnt && we) ram[adr[19:3]] <= wd;
        vrij <= $urandom_range(7) >= traag;
        // hort: een schrijfactie wordt pas toegestaan als de codering erop vastzit, en juist lang niet als de laatste coëfficiënt van een blok nog gelezen moet worden
        vast <= req && we && !gnt && !enc.door ? vast + 1 : 0; wacht <= req && we && !gnt ? wacht + 1 : 0;
        toe <= req && we && !gnt && (vast >= (enc.hv[1] && enc.h1_a[5:0] == 6'd63 ? hort : 1) || wacht > 1000);
        if (bezig) cycli <= cycli + 1;
    end
    integer k;
    initial begin
        if ($value$plusargs("n=%d", n) && $value$plusargs("nx=%d", nx) && $value$plusargs("ny=%d", ny) && $value$plusargs("stap=%d", stap) && $value$plusargs("traag=%d", traag)) ;
        if (!$value$plusargs("hort=%d", hort)) hort = 0;
        if ($value$plusargs("ram=%s", naam)) $readmemh(naam, ram, 0, n - 1);
        if ($value$plusargs("q=%s", naam)) $readmemh(naam, q);
        repeat (4) @(negedge clk); rst = 0;
        for (k = 0; k < 128; k = k + 1) begin q_we = 1; q_a = q[k][23:17]; q_a[6] = q[k][24]; q_a[5:0] = q[k][22:17]; q_d = q[k][16:0]; @(negedge clk); end
        q_we = 0;
        if ($value$plusargs("gam=%s", naam)) begin
            $readmemh(naam, gt); for (k = 0; k < 64; k = k + 1) begin gam_we = 1; gam_a = k[5:0]; gam_d = gt[k]; @(negedge clk); end
            gam_we = 0; gam = !$test$plusargs("gamuit");
        end
        start = 1; @(negedge clk); start = 0; gam = 0; gam_we = 1; gam_a = 6'd20; gam_d = 24'hFF00FF;     // schrijven tijdens een beeld telt niet
        nx = 0; ny = 0; stap = 0; @(negedge clk);
        while (bezig) @(negedge clk);
        repeat (4) @(negedge clk);
        $display("lengte %0d vol %0d cycli %0d", lengte, vol, cycli);
        if ($value$plusargs("uit=%s", naam)) begin f = $fopen(naam, "w"); for (k = 0; k < (lengte + 7) / 8; k = k + 1) $fwrite(f, "%h\n", ram[17'h10000 + k]); $fclose(f); end
        $finish;
    end
    initial #200000000 begin $display("vast: %b %b %b z %0d e %0d mx %0d my %0d", enc.p_bezet, enc.t_bezet, enc.k_bezet, enc.z, enc.e, enc.mx, enc.my); $finish; end
endmodule
