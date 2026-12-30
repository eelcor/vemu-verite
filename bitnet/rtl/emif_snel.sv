// emif_snel.sv - gedragsmodel van een DDR4-kanaal van de 1768 voor de lange lezer, met de aansluitingen van Intels regelaar (zoals fpga1768/emif_model.sv,
// maar dat model houdt de regelaar met opzet vaak op en meet dus niets over snelheid).
// Een woord van 576 bits per klokslag van 266,667 MHz. Bij verversen staat alles stil: elke 7,8 us (2.080 klokslagen) VERS klokslagen (tRFC 260 ns plus
// sluiten en openen van de rijen, samen 90 [A]). Hooguit OPEN woorden onderweg [A]. +lat= wachttijd [A], +haper= kans in procenten dat hij niet klaarstaat.
`timescale 1ns/1ps
`default_nettype none
module emif #(parameter AB = 16, VERS = 90, OPEN = 128) (
    input  wire         global_reset_n, pll_ref_clk, oct_rzqin,
    output wire  [0:0]  mem_ck, mem_ck_n, mem_act_n, mem_bg, mem_cke, mem_cs_n, mem_odt, mem_reset_n, mem_par,
    output wire  [16:0] mem_a,
    output wire  [1:0]  mem_ba,
    input  wire  [0:0]  mem_alert_n,
    inout  wire  [8:0]  mem_dqs, mem_dqs_n, mem_dbi_n,
    inout  wire  [71:0] mem_dq,
    output reg          local_cal_success, local_cal_fail, emif_usr_reset_n, emif_usr_clk, amm_ready_0,
    input  wire         amm_read_0, amm_write_0,
    input  wire  [24:0] amm_address_0,
    output reg  [575:0] amm_readdata_0,
    input  wire [575:0] amm_writedata_0,
    input  wire  [6:0]  amm_burstcount_0,
    input  wire  [71:0] amm_byteenable_0,
    output reg          amm_readdatavalid_0
);
    reg [575:0] mem [0:(1 << AB) - 1];
    reg [24:0]  q_a [0:1023];
    integer     q_t [0:1023];
    integer     wp = 0, rp = 0, t = 0, k, lat = 30, haper = 0, r, zaad, vers = 0, geleverd = 0;
    reg         houdt = 0;
    reg [609:0] vast;
    initial begin
        emif_usr_clk = 0; amm_readdatavalid_0 = 0; amm_ready_0 = 0; emif_usr_reset_n = 0; local_cal_success = 0; local_cal_fail = 0; zaad = 11;
        r = $value$plusargs("lat=%d", lat); r = $value$plusargs("haper=%d", haper); r = $value$plusargs("dzaad=%d", zaad);
        for (k = 0; k < (1 << AB); k = k + 1) mem[k] = {18{$random(zaad)}};
    end
    always #1.875 emif_usr_clk = !emif_usr_clk;
    wire [609:0] nu = {amm_read_0, amm_write_0, amm_address_0, amm_read_0 ? {569'd0, amm_burstcount_0} : amm_writedata_0};
    always @(posedge emif_usr_clk) begin
        t = t + 1; amm_readdatavalid_0 <= 0; amm_readdata_0 <= {576{1'bx}};
        if (!global_reset_n) t = 0;
        if (t == 200) begin emif_usr_reset_n <= 1; local_cal_success <= 1; end
        vers = t % 2080 < VERS;
        amm_ready_0 <= emif_usr_reset_n && wp - rp <= OPEN - 64 && !(vers && amm_write_0) && $unsigned($random(zaad)) % 100 >= haper;
        if (emif_usr_reset_n) begin
            if (amm_read_0 && amm_write_0 || ^{amm_read_0, amm_write_0} === 1'bx) begin $display("FOUT model: lezen en schrijven tegelijk of onbekend"); $finish(0); end
            if (houdt && nu !== vast) begin $display("FOUT model: aanvraag veranderde tijdens het wachten"); $finish(0); end
            houdt = (amm_read_0 || amm_write_0) && !amm_ready_0; vast = nu;
            if (amm_ready_0 && amm_write_0) for (k = 0; k < 72; k = k + 1) if (amm_byteenable_0[k]) mem[amm_address_0[AB-1:0]][8*k +: 8] = amm_writedata_0[8*k +: 8];
            if (amm_ready_0 && amm_read_0) begin
                if (amm_burstcount_0 == 0 || amm_burstcount_0 > 64) begin $display("FOUT model: aanvraag van %0d woorden", amm_burstcount_0); $finish(0); end
                for (k = 0; k < amm_burstcount_0; k = k + 1) begin q_a[(wp + k) % 1024] = amm_address_0 + k; q_t[(wp + k) % 1024] = t + lat + (haper > 0 ? $unsigned($random(zaad)) % 20 : 0); end
                wp = wp + amm_burstcount_0;
            end
        end
        if (rp != wp && t >= q_t[rp % 1024] && !vers) begin amm_readdatavalid_0 <= 1; amm_readdata_0 <= mem[q_a[rp % 1024][AB-1:0]]; rp = rp + 1; geleverd = geleverd + 1; end
    end
endmodule
`default_nettype wire
