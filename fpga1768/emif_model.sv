// emif_model.sv - gedragsmodel van de DDR4-regelaar van Intel voor de simulatie: wisselende wachttijden, antwoorden in volgorde.
`timescale 1ns/1ps
module emif (
    input  wire         global_reset_n, pll_ref_clk, oct_rzqin,
    output wire  [0:0]  mem_ck, mem_ck_n, mem_act_n, mem_bg, mem_cke, mem_cs_n, mem_odt, mem_reset_n, mem_par,
    output wire  [16:0] mem_a,
    output wire  [1:0]  mem_ba,
    input  wire  [0:0]  mem_alert_n,
    inout  wire  [8:0]  mem_dqs, mem_dqs_n, mem_dbi_n,
    inout  wire  [71:0] mem_dq,
    output reg          local_cal_success, local_cal_fail, emif_usr_reset_n,
    output reg          emif_usr_clk,
    output reg          amm_ready_0,
    input  wire         amm_read_0, amm_write_0,
    input  wire  [24:0] amm_address_0,
    output reg  [575:0] amm_readdata_0,
    input  wire [575:0] amm_writedata_0,
    input  wire  [6:0]  amm_burstcount_0,
    input  wire  [71:0] amm_byteenable_0,
    output reg          amm_readdatavalid_0
);
`ifdef RISCV
    localparam AB = 22;                                      // 256 MB vanaf 0
    function [AB-1:0] plek(input [24:0] a); plek = a[21:0]; endfunction
`elsif DOS
    localparam AB = 22;                                      // 128 MB vanaf 0 en 128 MB vanaf 256 MB (de schijf van de DOS-pc)
    function [AB-1:0] plek(input [24:0] a); plek = {a[22], a[20:0]}; endfunction
`else
    localparam AB = 16;                                      // 4 MB; hogere adresbits worden nagekeken op spiegeling in de losse proef
    function [AB-1:0] plek(input [24:0] a); plek = a[AB-1:0]; endfunction
`endif
    reg [575:0] mem [0:(1 << AB) - 1];
    reg [24:0]  q_a [0:63];
    integer     q_t [0:63];
    integer     wp = 0, rp = 0, t = 0, k, laatst = 0, zaad = 1;
    initial begin emif_usr_clk = 0; amm_readdatavalid_0 = 0; amm_ready_0 = 0; emif_usr_reset_n = 0; local_cal_success = 0; local_cal_fail = 0;
        for (k = 0; k < (1 << AB); k = k + 1) mem[k] = {18{$random}}; end
    always #1.875 emif_usr_clk = !emif_usr_clk;
    always @(posedge emif_usr_clk) begin
        t <= t + 1; amm_readdatavalid_0 <= 0; amm_readdata_0 <= {576{1'bx}};
        if (!global_reset_n) begin emif_usr_reset_n <= 0; local_cal_success <= 0; t <= 0; end
        else if (t == 300) begin emif_usr_reset_n <= 1; local_cal_success <= 1; end
        amm_ready_0 <= emif_usr_reset_n && wp - rp < 40 && $random(zaad) % 4 != 0;
        if (amm_ready_0 && emif_usr_reset_n) begin
            if (amm_read_0 && amm_write_0) begin $display("FOUT: lezen en schrijven tegelijk"); $finish; end
            if (amm_write_0) for (k = 0; k < 72; k = k + 1) if (amm_byteenable_0[k]) mem[plek(amm_address_0)][8*k +: 8] <= amm_writedata_0[8*k +: 8];
            if (amm_read_0) begin
                for (k = 0; k < amm_burstcount_0; k = k + 1) begin q_a[(wp + k) % 64] = amm_address_0 + k; q_t[(wp + k) % 64] = t + 25 + $urandom(zaad) % 20 + ($urandom(zaad) % 30 == 0 ? 80 : 0); end
                wp = wp + amm_burstcount_0;
            end
        end
        if (rp != wp && t >= q_t[rp % 64]) begin amm_readdatavalid_0 <= 1; amm_readdata_0 <= mem[plek(q_a[rp % 64])]; rp = rp + 1; end
    end
endmodule
