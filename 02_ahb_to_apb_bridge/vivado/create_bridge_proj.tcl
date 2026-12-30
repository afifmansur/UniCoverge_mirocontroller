# Portable Vivado 2025.2 project builder for AHB-to-APB Bridge
set script_dir [file normalize [file dirname [info script]]]
set ip_dir     [file normalize "$script_dir/.."]
set proj_dir   "$script_dir/ahb_to_apb_proj"

create_project ahb_to_apb_proj $proj_dir -part xc7a35tcsg324-1 -force
add_files -fileset sources_1 -norecurse [list \
  "$ip_dir/rtl/ahb_to_apb_bridge.v" \
  "$ip_dir/rtl/apb_interconnect_decoder.v" \
  "$ip_dir/rtl/apb_scratch_ram.v" \
]
add_files -fileset sim_1 -norecurse [list "$ip_dir/tb/tb_ahb_to_apb_full_verif.sv"]
set_property file_type SystemVerilog [get_files -of_objects [get_filesets sim_1] -filter {NAME =~ "*.sv"}]
set_property top ahb_to_apb_bridge [get_filesets sources_1]
set_property top tb_ahb_to_apb_full_verif [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
close_project
puts "==> Created ahb_to_apb_proj.xpr"
