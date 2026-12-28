# De processor loopt op de halve klok; pc_klein.sv en de resetketen gaan zelf veilig van de ene klok naar de andere.
create_generated_clock -name clk_pc -source [get_ports clk_u59] -divide_by 2 [get_registers clk_pc]
set_clock_groups -asynchronous -group clk_pc
