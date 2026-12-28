// klokkies.sv - kiest een van vier klokken zonder halve pulsen: de oude klok gaat pas uit na zijn eigen dalende flank, de nieuwe pas aan als alle andere uit zijn.
// Alle vier de klokken moeten lopen. Tijdens het wisselen staat de uitgang een paar slagen stil; houd de schakeling erachter dan in reset.
`default_nettype none
module klokkies (
    input  wire  [3:0] in,
    input  wire  [1:0] kies,                                 // hoeft niet bij een van de klokken te horen
    output wire        uit                                   /* synthesis keep */
);
    reg  [3:0] s1 = 0, s2 = 0, en = 0;
    genvar g;
    generate for (g = 0; g < 4; g = g + 1) begin : k
        wire vraag = kies == g && (en & ~(4'd1 << g)) == 0;
        always @(posedge in[g]) begin s1[g] <= vraag; s2[g] <= s1[g] && vraag; end
        always @(negedge in[g]) en[g] <= s2[g];
    end endgenerate
    assign uit = |(in & en);
endmodule
`default_nettype wire
