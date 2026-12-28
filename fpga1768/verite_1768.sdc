create_clock -name clk -period 10.0 [get_ports clk_u59]
create_clock -name tck -period 33.3 [get_ports altera_reserved_tck]
derive_clock_uncertainty
set_clock_groups -asynchronous -group clk -group tck
set_false_path -to [get_ports {leds[*]}]
