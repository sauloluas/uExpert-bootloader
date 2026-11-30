if {[info exists ::env(FSDB_FILE)] && $::env(FSDB_FILE) ne ""} {
  set _fsdb $::env(FSDB_FILE)
} else {
  set _fsdb "tb_bootloader.fsdb"
}
call [format {$fsdbDumpfile("%s")} $_fsdb]
call {$fsdbDumpvars(0, tb_bootloader)}
call {$fsdbDumpMDA}
run
