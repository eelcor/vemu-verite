# De Voodoo loopt op de halve klok. Alle overgangen lopen over voodoo_rij (Gray-tellers) of een wisselbit, dus de klokken gelden als los van elkaar.
create_generated_clock -name clk_vd -source [get_ports clk_u59] -divide_by 2 [get_registers vd_clk]
set_clock_groups -asynchronous -group clk_vd
# Alle bits van een teller binnen een tik van de snelste klok bij elkaar.
foreach r {h_rij g_rij a_rij} { foreach t {wg rg} {
    set_max_skew -from [get_registers "vdx|host|$r|$t\[*\]"] -to [get_registers "vdx|host|$r|${t}1\[*\]"] 5.0
    set_net_delay -max 5.0 -from [get_registers "vdx|host|$r|$t\[*\]"] -to [get_registers "vdx|host|$r|${t}1\[*\]"]
} }
# Voodoo 2: de stand van de CMDFIFO; stil vanaf twee tikken van v_clk voor het wisselbit.
if {[get_collection_size [get_registers -nowarn {vdx|host|*kq[*]}]] > 0} { set_net_delay -max 8.0 -from [get_registers {vdx|host|*kq[*]}] -to [get_registers {vdx|host|kr_ptr[*] vdx|host|kr_aan}] }
# Woorden die stilstaan als het wisselbit na twee of meer tikken van 10 ns aankomt.
set_net_delay -max 8.0 -from [get_registers {vdx|host|s_*}] -to [get_registers {vdx|host|zicht[*] vdx|host|stap_b[*] vdx|host|breed[*] vdx|host|hoog[*] vdx|host|aan vdx|host|beeld_n[*]}]
set_net_delay -max 8.0 -from [get_registers {vdx|vg_q[*]}] -to [get_registers {vdx|gam_a[*] vdx|gam_d[*]}]
# Quartus 25.3 meldt hier "No path was found"; meet dit pad daarom na met report_path (ronde 43: 5,63 ns).
set_net_delay -max 8.0 -from [get_registers {vdx|host|v_q[*]}] -to [get_registers {vdx|host|b_rd[*]}]
