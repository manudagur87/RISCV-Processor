# Recreates the Vivado project from the sources in this repo.
#
# Usage (from the repo root):
#   vivado -mode batch -source scripts/create_project.tcl
# or, in the Vivado Tcl console:
#   cd <repo root>; source scripts/create_project.tcl
#
# The project is created in ./vivado (ignored by git). Open vivado/RISCV_Pipeline.xpr afterwards.

set root [file normalize [file join [file dirname [info script]] ..]]
set proj_dir [file join $root vivado]

create_project RISCV_Pipeline $proj_dir -part xc7a100tcsg324-1 -force

# Design sources: RTL + the program/data memory images ($readmemh finds them by file name)
add_files -fileset sources_1 [glob [file join $root rtl *.v] [file join $root rtl *.vhd]]
add_files -fileset sources_1 [list [file join $root mem AA_IROM.mem] [file join $root mem AA_DMEM.mem]]
set_property top TOP [get_filesets sources_1]

# Constraints (Nexys 4, non-DDR)
add_files -fileset constrs_1 [file join $root constraints TOP_Nexys4.xdc]

# Simulation sources
add_files -fileset sim_1 [glob [file join $root sim *.v]]
set_property top test_Wrapper_sudoku_bp [get_filesets sim_1]

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "Project created: [file join $proj_dir RISCV_Pipeline.xpr]"
