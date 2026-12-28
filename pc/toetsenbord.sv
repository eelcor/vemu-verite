// toetsenbord.sv - 8042 met toetsenbord zoals een pc het ziet: poort 60 en 64, IRQ1, A20 en herstart, plus poort 92.
//
// De host geeft codes van set 1 (t_v, t_d); dat is wat de pc met vertaling aan ook leest. De vertaalbit doet hier dus niets. Er is geen muis.
`default_nettype none
module toetsenbord #(parameter GAT = 2000) (                 // zoveel klokken tussen twee bytes, zodat elke byte een eigen interrupt geeft
    input  wire        clk, rst_n,
    input  wire        c60, c64, c92, rd, wr,
    input  wire  [7:0] wd,
    output reg   [7:0] q,
    input  wire        t_v,
    input  wire  [7:0] t_d,
    output wire        irq,
    output wire        a20,
    output reg         herstart                              // één klok
);
    reg  [7:0]  cb, uit, cmd;                                // opdrachtbyte, uitvoerbyte, opdracht die op een byte wacht
    reg         vol, wacht, was_c, a20_k, a20_92, k_arg, scan;
    reg  [15:0] gat;
    reg  [7:0]  t_m [0:15], r_m [0:7];                       // toetsen, en antwoorden van de regelaar (die gaan voor)
    reg  [4:0]  t_w, t_r;
    reg  [3:0]  r_w, r_r;
    wire        r_iets = r_w != r_r, t_iets = t_w != t_r;
    assign irq = vol && cb[0];
    assign a20 = a20_k || a20_92;

    // hooguit drie antwoorden tegelijk
    reg  [1:0]  n;
    reg  [7:0]  a0, a1, a2;
    always @* begin
        n = 0; a0 = 8'hFA; a1 = 8'hAA; a2 = 8'h41;
        if (wr && c64) case (wd)
            8'h20: begin n = 1; a0 = cb; end
            8'hAA: begin n = 1; a0 = 8'h55; end
            8'hAB: begin n = 1; a0 = 8'h00; end
            8'hA9: begin n = 1; a0 = 8'h01; end              // muis: niet aangesloten
            8'hC0: begin n = 1; a0 = 8'h80; end
            8'hD0: begin n = 1; a0 = {3'b110, vol, 2'b00, a20_k, 1'b1}; end
            default: ;
        endcase
        else if (wr && c60 && wacht) begin if (cmd == 8'hD2) begin n = 1; a0 = wd; end end
        else if (wr && c60) begin
            n = 1;
            if (!k_arg) case (wd)
                8'hFF: n = 2;
                8'hEE: a0 = 8'hEE;
                8'hF2: begin n = 3; a1 = 8'hAB; end
                default: ;
            endcase
        end
    end
    always @(posedge clk) begin
        herstart <= 0;
        q <= c92 ? {6'd0, a20_92, 1'b0} : c64 ? {4'b0001, was_c, cb[2], 1'b0, vol} : uit;
        if (gat != 0) gat <= gat - 16'd1;
        if (rd && c60 && vol) begin vol <= 0; gat <= GAT; end
        if (!vol && gat == 0 && !(rd && c60)) begin
            if (r_iets) begin uit <= r_m[r_r[2:0]]; r_r <= r_r + 4'd1; vol <= 1; end
            else if (t_iets && !cb[4] && scan) begin uit <= t_m[t_r[3:0]]; t_r <= t_r + 5'd1; vol <= 1; end
        end
        if (t_v && t_w - t_r != 5'd16) begin t_m[t_w[3:0]] <= t_d; t_w <= t_w + 5'd1; end
        if (n >= 1) r_m[r_w[2:0]] <= a0;
        if (n >= 2) r_m[r_w[2:0] + 3'd1] <= a1;
        if (n >= 3) r_m[r_w[2:0] + 3'd2] <= a2;
        r_w <= r_w + n;
        if (wr && c64) begin
            was_c <= 1; wacht <= 0; cmd <= wd;
            case (wd)
                8'h60, 8'hD1, 8'hD2, 8'hD3, 8'hD4: wacht <= 1;
                8'hAD: cb[4] <= 1;
                8'hAE: cb[4] <= 0;
                8'hA7: cb[5] <= 1;
                8'hA8: cb[5] <= 0;
                8'hDD: a20_k <= 0;
                8'hDF: a20_k <= 1;
                8'hFE: herstart <= 1;
                default: ;
            endcase
        end
        if (wr && c60) begin
            was_c <= 0; wacht <= 0;
            if (wacht) begin
                if (cmd == 8'h60) cb <= wd;
                if (cmd == 8'hD1) begin a20_k <= wd[1]; herstart <= !wd[0]; end
            end else begin
                k_arg <= !k_arg && (wd == 8'hED || wd == 8'hF0 || wd == 8'hF3);
                cb[4] <= 0;                                  // een byte naar het toetsenbord zet de lijn weer open
                if (!k_arg) begin
                    if (wd == 8'hF5) scan <= 0;
                    if (wd == 8'hF4 || wd == 8'hF6 || wd == 8'hFF) scan <= 1;
                    if (wd == 8'hFF) t_r <= t_w;
                end
            end
        end
        if (wr && c92) begin a20_92 <= wd[1]; herstart <= wd[0]; end
        if (!rst_n) begin
            cb <= 8'h45; vol <= 0; wacht <= 0; was_c <= 0; a20_k <= 1; a20_92 <= 0; k_arg <= 0; scan <= 1; gat <= 0; t_w <= 0; t_r <= 0; r_w <= 0; r_r <= 0; herstart <= 0; uit <= 0; cmd <= 0;
        end
    end
endmodule
`default_nettype wire
