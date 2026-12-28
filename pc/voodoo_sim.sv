// voodoo_sim.sv - de Voodoo met zijn PCI-kant als los model voor QEMU (pc/qemu/voodoo_model.cpp): klokken, bus en geheugen komen van buiten.
`default_nettype none
module voodoo_sim (
    input  wire clk, v_clk, rst,
    input  wire b_req, b_we, b_io, input wire [31:0] b_adres, input wire [3:0] b_be, input wire [31:0] b_wd, output wire b_ack, output wire [31:0] b_rd,
    output wire m_req, m_we, output wire [31:0] m_addr, output wire [7:0] m_be, output wire [63:0] m_wdata, input wire m_gnt, m_rv, input wire [63:0] m_rdata,
    output wire [31:0] zicht, output wire [15:0] stap_b, output wire [10:0] breed, hoog, output wire [7:0] beeld_n, output wire aan, output wire [15:0] rij_n);
    voodoo #(.BEELD(200_000), .ALLEEN(1)) kaart (.b_addr(b_adres[31:2]), .mijn(), .k_v(1'b0), .k_d(32'd0), .k_pop(), .k_aan(), .stop(1'b0), .onrust(), .straal_n(),
        .m_bezig(), .m_wacht(), .m_woord(), .gam_we(), .gam_a(), .gam_d(), .*);
endmodule
`default_nettype wire
