## Обмеження для часового аналізу: системний такт 100 МГц (період 10 нс)
create_clock -period 10.000 -name sys_clk [get_ports clk]
