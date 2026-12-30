# ==============================================================================
# Digilent Arty A7-35T (xc7a35tcsg324-1) Pin Constraints for fpga_top
# (Commented Basys 3 alternatives included below each signal)
# ==============================================================================

# 100 MHz System Clock
set_property -dict { PACKAGE_PIN E3   IOSTANDARD LVCMOS33 } [get_ports { clk_100mhz_i }];
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_100mhz_i }];
# Basys 3: PACKAGE_PIN W5

# Active-Low Reset (Arty A7 CPU_RESET pushbutton)
set_property -dict { PACKAGE_PIN C2   IOSTANDARD LVCMOS33 } [get_ports { rst_n_i }];
# Basys 3 (NOTE: active-high button U18 — invert in top wrapper!): PACKAGE_PIN U18

# LEDs (driven by APB GPIO[3:0])
set_property -dict { PACKAGE_PIN H5   IOSTANDARD LVCMOS33 } [get_ports { led_o[0] }];
set_property -dict { PACKAGE_PIN J5   IOSTANDARD LVCMOS33 } [get_ports { led_o[1] }];
set_property -dict { PACKAGE_PIN T9   IOSTANDARD LVCMOS33 } [get_ports { led_o[2] }];
set_property -dict { PACKAGE_PIN T10  IOSTANDARD LVCMOS33 } [get_ports { led_o[3] }];
# Basys 3: U16, E19, U19, V19

# Slide Switches (read via APB GPIO[3:0])
set_property -dict { PACKAGE_PIN A8   IOSTANDARD LVCMOS33 } [get_ports { sw_i[0] }];
set_property -dict { PACKAGE_PIN C11  IOSTANDARD LVCMOS33 } [get_ports { sw_i[1] }];
set_property -dict { PACKAGE_PIN C10  IOSTANDARD LVCMOS33 } [get_ports { sw_i[2] }];
set_property -dict { PACKAGE_PIN A10  IOSTANDARD LVCMOS33 } [get_ports { sw_i[3] }];
# Basys 3: V17, V16, W16, W17

# Pushbuttons (read via APB GPIO[7:4])
set_property -dict { PACKAGE_PIN D9   IOSTANDARD LVCMOS33 } [get_ports { btn_i[0] }];
set_property -dict { PACKAGE_PIN C9   IOSTANDARD LVCMOS33 } [get_ports { btn_i[1] }];
set_property -dict { PACKAGE_PIN B9   IOSTANDARD LVCMOS33 } [get_ports { btn_i[2] }];
set_property -dict { PACKAGE_PIN B8   IOSTANDARD LVCMOS33 } [get_ports { btn_i[3] }];
# Basys 3: T18, W19, T17, U17
