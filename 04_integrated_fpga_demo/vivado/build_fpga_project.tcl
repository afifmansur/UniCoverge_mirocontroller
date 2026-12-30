# Portable Vivado 2025.2 FPGA Demo Project Builder (CPU + AHB->APB Bridge + GPIO)
# Target: Digilent Arty A7-35T (xc7a35tcsg324-1)
set script_dir [file normalize [file dirname [info script]]]
set demo_dir   [file normalize "$script_dir/.."]
set repo_root  [file normalize "$demo_dir/.."]
set proj_dir   "$script_dir/fpga_demo_proj"

create_project fpga_demo_proj $proj_dir -part xc7a35tcsg324-1 -force
set_property include_dirs [list "$repo_root/01_ibex_cpu_core/inc"] [get_filesets sources_1]
set_property include_dirs [list "$repo_root/01_ibex_cpu_core/inc"] [get_filesets sim_1]
set_property verilog_define {SYNTHESIS} [get_filesets sources_1]
set_property verilog_define {SYNTHESIS} [get_filesets sim_1]

# 1. Ibex Core RTL
set fp [open "$repo_root/01_ibex_cpu_core/rtl/filelist.txt" r]
set ibex_files [list]
while {[gets $fp line] >= 0} {
  set line [string trim $line]
  if {$line ne ""} { lappend ibex_files "$repo_root/01_ibex_cpu_core/rtl/$line" }
}
close $fp
add_files -fileset sources_1 -norecurse $ibex_files

# 2. AHB-to-APB Bridge & APB Decoder
add_files -fileset sources_1 -norecurse [list \
  "$repo_root/02_ahb_to_apb_bridge/rtl/ahb_to_apb_bridge.v" \
  "$repo_root/02_ahb_to_apb_bridge/rtl/apb_interconnect_decoder.v" \
  "$repo_root/02_ahb_to_apb_bridge/rtl/apb_scratch_ram.v" \
]

# 3. APB GPIO
add_files -fileset sources_1 -norecurse [list "$repo_root/03_apb_gpio/rtl/apb_gpio.sv"]

# 4. Integrated FPGA Top & Firmware
add_files -fileset sources_1 -norecurse [list \
  "$demo_dir/rtl/ibex_obi_to_ahb.sv" \
  "$demo_dir/rtl/ahb_arbiter.v" \
  "$demo_dir/rtl/ahb_m2s_mux.v" \
  "$demo_dir/rtl/ahb_interconnect.v" \
  "$demo_dir/rtl/ahb_sram_slave.v" \
  "$demo_dir/rtl/ibex_cpu_bridge_gpio_mcu.sv" \
  "$demo_dir/rtl/fpga_top.sv" \
  "$demo_dir/rtl/boot_firmware.mem" \
]
set_property file_type SystemVerilog [get_files -of_objects [get_filesets sources_1] -filter {NAME =~ "*.sv"}]

# Constraints & Simulation
add_files -fileset constrs_1 -norecurse [list "$demo_dir/constraints/arty_a7_35t.xdc"]
add_files -fileset sim_1 -norecurse [list "$demo_dir/tb/tb_fpga_demo.sv"]
set_property file_type SystemVerilog [get_files -of_objects [get_filesets sim_1] -filter {NAME =~ "*.sv"}]

set_property top fpga_top [get_filesets sources_1]
set_property top tb_fpga_demo [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
close_project
puts "==> Created fpga_demo_proj.xpr (top=fpga_top, sim=tb_fpga_demo)"
