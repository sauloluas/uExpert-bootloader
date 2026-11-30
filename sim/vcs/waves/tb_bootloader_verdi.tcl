# Verdi post-simulation script.
# Run with: verdi -ssf <fsdb> -play sim/vcs/waves/tb_bootloader_verdi.tcl

proc add_sig {path {radix ""}} {
  if {[catch {
    if {$radix eq ""} {
      wvAddSignal $path
    } else {
      wvAddSignal -radix $radix $path
    }
  } reason]} {
    puts "WAVE NOTE: skipped $path ($reason)"
  }
}

wvCreateWindow

# Clock / reset
add_sig /tb_bootloader/clk
add_sig /tb_bootloader/rst

# UART: sinal físico até o byte pronto
add_sig /tb_bootloader/uart_rx
add_sig /tb_bootloader/dut/uart_rx_i
add_sig /tb_bootloader/dut/u_uart/rx_sync_q
add_sig /tb_bootloader/dut/u_uart/rx_state_q hex
add_sig /tb_bootloader/dut/u_uart/rx_valid_q
add_sig /tb_bootloader/dut/u_uart/rx_data_q hex

# Core: o que o bootloader está executando
add_sig /tb_bootloader/tb_trace_valid
add_sig /tb_bootloader/tb_trace_pc hex
add_sig /tb_bootloader/tb_trace_trap
add_sig /tb_bootloader/tb_trace_cause hex

# Diagnóstico do TB
add_sig /tb_bootloader/app_seen
add_sig /tb_bootloader/trap_seen
add_sig /tb_bootloader/last_pc hex

# TCM: o que chegou na memória
add_sig /tb_bootloader/dut/u_tcm/mem\[4096\] hex
add_sig /tb_bootloader/dut/u_tcm/mem\[8192\] hex
add_sig /tb_bootloader/dut/u_tcm/mem\[16383\] hex

catch {wvZoomAll}
