## Обмеження для часового аналізу (TimeQuest): системний такт 100 МГц
create_clock -name sys_clk -period 10.000 [get_ports clk]
derive_clock_uncertainty
