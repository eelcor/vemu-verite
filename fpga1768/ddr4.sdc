# De klok van de chip en die van de DDR4-regelaar staan los van elkaar; de overgang loopt over klok_fifo (Gray-tellers).
set_clock_groups -asynchronous -group [get_clocks clk]
set_false_path -to [get_registers {k?|cal_g[0] k?|cal_f[0]}]
# Alle bits van een teller binnen een tik van de snelste klok bij elkaar. `retour` gebruikt zijn leesteller niet terug: daar is altijd ruimte.
foreach k {k1 k2} { foreach {f t} {heen wg heen rg retour wg} {
    set_max_skew -from [get_registers "$k|*$f|$t\[*\]"] -to [get_registers "$k|*$f|${t}1\[*\]"] 3.0
    set_net_delay -max 3.0 -from [get_registers "$k|*$f|$t\[*\]"] -to [get_registers "$k|*$f|${t}1\[*\]"]
} }
