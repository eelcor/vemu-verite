// sdram_model.sv - model van de SDRAM-chips voor de testbank. Meldt elke opdracht die te vroeg komt of niet mag.
`default_nettype none
module sdram_model #(parameter RCD = 3, RP = 3, RAS = 6, CL = 3, WR = 2, RFC = 9, VERVERS = 1000) (
    input  wire         clk, ras_n, cas_n, we_n, ba,
    input  wire  [10:0] ma,
    input  wire  [7:0]  dqm,
    input  wire         dq_oe,
    input  wire  [63:0] dq_o,
    output wire  [63:0] dq_i
);
    reg [63:0] mem [0:524287];
    reg [1:0]  open = 0;
    reg [9:0]  rij [0:1];
    integer t = 0, t_act [0:1], t_pre [0:1], t_schr [0:1], t_ref = -100, t_vorig = 0, fouten = 0, instel = 0, i;
    reg [63:0] p [1:CL];
    reg [CL:1] pv = 0;
    initial for (i = 0; i < 2; i = i + 1) begin t_act[i] = -100; t_pre[i] = -100; t_schr[i] = -100; end
    assign dq_i = pv[CL] ? p[CL] : 64'hXXXXXXXXXXXXXXXX;     // alleen in de juiste cyclus staat er iets op de bus
    task fout(input [8*40-1:0] s); begin fouten = fouten + 1; if (fouten < 10) $display("SDRAM-fout op %0d: %0s", t, s); end endtask
    wire [18:0] a = {rij[ba], ba ^ (^rij[ba]), ma[7:0]};       // terug naar het gewone adres, zodat mem gewoon in te laden is
    always @(posedge clk) begin
        t <= t + 1;
        if (instel && t - t_vorig > VERVERS) begin fout("te laat ververst"); t_vorig <= t; end
        for (i = 2; i <= CL; i = i + 1) p[i] <= p[i - 1];
        pv <= {pv[CL-1:1], {ras_n, cas_n, we_n} == 3'b101};
        if (dq_oe && pv[CL]) fout("schrijven terwijl er leesgegevens op de bus staan");
        if (dq_oe && {ras_n, cas_n, we_n} != 3'b100) fout("bus gestuurd zonder schrijfopdracht");
        case ({ras_n, cas_n, we_n})
            3'b011: begin
                if (open[ba]) fout("activeren van een open bank");
                if (t - t_pre[ba] < RP) fout("RP");
                if (t - t_ref < RFC) fout("RFC bij activeren");
                if (!instel) fout("niet ingesteld");
                open[ba] <= 1; rij[ba] <= ma[9:0]; t_act[ba] <= t;
            end
            3'b010: for (i = 0; i < 2; i = i + 1) if ((ma[10] || ba == i) && (open[i] || !ma[10])) begin
                if (t - t_act[i] < RAS) fout("RAS");
                if (t - t_schr[i] < WR) fout("WR");
                open[i] <= 0; t_pre[i] <= t;
            end
            3'b101, 3'b100: begin
                if (!open[ba]) fout("kolom in een gesloten bank");
                if (t - t_act[ba] < RCD) fout("RCD");
                if (we_n) p[1] <= mem[a];
                else begin
                    if (!dq_oe) fout("schrijven zonder gegevens");
                    if (pv != 0 && pv[CL]) fout("busconflict");
                    for (i = 0; i < 8; i = i + 1) if (!dqm[i]) mem[a][8 * i +: 8] <= dq_o[8 * i +: 8];
                    t_schr[ba] <= t;
                end
            end
            3'b001: begin
                if (open != 0) fout("verversen met een open bank");
                if (t - t_pre[0] < RP || t - t_pre[1] < RP) fout("RP bij verversen");
                if (t - t_ref < RFC) fout("RFC");
                t_ref <= t; t_vorig <= t;
            end
            3'b000: begin if (ma[6:4] != CL) fout("latentie"); instel <= 1; end
            default: ;
        endcase
    end
endmodule
`default_nettype wire
