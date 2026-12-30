# Portable Vivado 2025.2 project builder for standalone Ibex RV32IMC Core
set script_dir [file normalize [file dirname [info script]]]
set ip_dir     [file normalize "$script_dir/.."]
set proj_dir   "$script_dir/ibex_core_proj"

create_project ibex_core_proj $proj_dir -part xc7a35tcsg324-1 -force
set_property include_dirs [list "$ip_dir/inc"] [get_filesets sources_1]
set_property include_dirs [list "$ip_dir/inc"] [get_filesets sim_1]
set_property verilog_define {SYNTHESIS} [get_filesets sources_1]
set_property verilog_define {SYNTHESIS} [get_filesets sim_1]

set fp [open "$ip_dir/rtl/filelist.txt" r]
set files [list]
while {[gets $fp line] >= 0} {
  set line [string trim $line]
  if {$line ne ""} { lappend files "$ip_dir/rtl/$line" }
}
close $fp
add_files -fileset sources_1 -norecurse $files
add_files -fileset sim_1 -norecurse [list "$ip_dir/tb/tb_ibex_full_verif.sv"]
set_property file_type SystemVerilog [get_files -of_objects [get_filesets sources_1] -filter {NAME =~ "*.sv"}]
set_property file_type SystemVerilog [get_files -of_objects [get_filesets sim_1] -filter {NAME =~ "*.sv"}]
set_property top ibex_top [get_filesets sources_1]
set_property top tb_ibex_full_verif [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
close_project
puts "==> Created ibex_core_proj.xpr"
