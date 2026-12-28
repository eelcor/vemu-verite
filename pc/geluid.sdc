# De OPL3 loopt op een kwart van de klok. Wat van en naar die klok gaat, loopt over de FIFO van de OPL3 (Gray-tellers) of een wisselbit
# waarbij de gegevens stilstaan (geluid.sv en cdc_vector_handshake_continuous van z86_pc), dus de klokken gelden als los van elkaar.
create_generated_clock -name a_clk -source [get_ports clk_u59] -divide_by 4 [get_registers a_clk]
set_clock_groups -asynchronous -group a_clk
