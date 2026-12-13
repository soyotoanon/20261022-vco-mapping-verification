set root [file normalize [file join [file dirname [info script]] ..]]
set version F630
if {[llength $argv] == 1} {set version [lindex $argv 0]}
if {[llength $argv]>1 || $version ne "F630"} {error "F630 only"}
set image light_lock_top.bit
set path [file join $root bitstream $image]
if {![file isfile $path]} {error "Missing $path"}
puts "RAM image $version ($path)"
if {![info exists ::env(D16_JTAG_SERIAL)] || ![regexp {^[a-zA-Z0-9_-]+$} $::env(D16_JTAG_SERIAL)]} {
    error "Set D16_JTAG_SERIAL to the exact JTAG cable serial before programming"
}
set cable $::env(D16_JTAG_SERIAL)
open_hw_manager
connect_hw_server -url localhost:3121
set target {}
foreach t [get_hw_targets] {if {[string equal [lindex [split $t /] end] $cable]} {set target $t}}
if {$target eq ""} {error "Requested board not connected"}
current_hw_target $target
open_hw_target
set dev [lindex [get_hw_devices xc7a35t*] 0]
if {$dev eq ""} {error "Expected xc7a35t device"}
current_hw_device $dev
set_property PROGRAM.FILE $path $dev
program_hw_devices $dev
refresh_hw_device -update_hw_probes false $dev
set done [get_property REGISTER.IR.BIT5_DONE $dev]
set id [string tolower [get_property REGISTER.USERCODE $dev]]
puts "RAM_DONE=$done RAM_USERCODE=$id"
if {![regexp {^(0x)?f630d016$} $id]} {error "Unexpected FPGA revision after RAM load"}
close_hw_target
disconnect_hw_server
close_hw_manager
if {![string is true -strict $done]} {error "FPGA configuration DONE not asserted"}
