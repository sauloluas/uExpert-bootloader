module tb_bootloader #(
  parameter int unsigned TCM_BYTES          = 64 * 1024,
  // Igual ao CLKS_PER_BIT de rv32_uart.sv (50 MHz / 115200 ≈ 434).
  // Muda só se CLK_FREQ_HZ ou BAUD_RATE mudarem no RTL.
  parameter int unsigned BAUD_DIV           = 434,
  // Tempo (em ciclos) após o último bit para o app rodar e escrever PASS.
  // 500K = 5 ms @ 100 MHz — folgado para app pequeno.
  parameter int unsigned APP_TIMEOUT_CYCLES = 500_000
);
  timeunit 1ns;
  timeprecision 1ps;

  // Última palavra da TCM (0x0000_FFFC). Bootloader/app escrevem PASS=1
  // ou FAIL=(code<<1)|1 aqui. Índice, não endereço.
  localparam int unsigned TOHOST_WORD = (TCM_BYTES / 4) - 1;

  // ---- Clock / reset ------------------------------------------------------
  logic clk;
  logic rst;
  always #5 clk = ~clk;              // 100 MHz

  // ---- Linha serial -------------------------------------------------------
  logic uart_rx;                     // TB dirige
  logic uart_tx;                     // DUT dirige (não checado aqui)

  // ---- Observação do trace (evita dependência de caminho hierárquico) ----
  logic        tb_trace_valid;
  logic [31:0] tb_trace_pc;
  logic        tb_trace_trap;
  logic [4:0]  tb_trace_cause;

  // ---- DUT ---------------------------------------------------------------
  soc_tcm_top #(
    .RESET_VECTOR (32'h0000_0000),
    .TCM_BYTES    (TCM_BYTES)
  ) dut (
    .clk_i         (clk),
    .rst_i         (rst),
    .uart_rx_i     (uart_rx),
    .uart_tx_o     (uart_tx),
    .gpio_in_i     ('0),             // silencia o warning TFIPC de porta aberta
    .trace_valid_o (tb_trace_valid), // conecta os 4 sinais de trace ao TB
    .trace_pc_o    (tb_trace_pc),
    .trace_trap_o  (tb_trace_trap),
    .trace_cause_o (tb_trace_cause)
  );

  // ---- Imagens ------------------------------------------------------------
  localparam int unsigned APP_DATA_MAX_WORDS = 512;   // 2 KiB > 6 words esperadas
  localparam int unsigned APP_CODE_MAX_WORDS = 2048;  // 8 KiB > 337 words esperadas

  logic [31:0] app_data [0:APP_DATA_MAX_WORDS-1];
  logic [31:0] app_code [0:APP_CODE_MAX_WORDS-1];
  int unsigned data_words;
  int unsigned code_words;

  initial begin
    string bootloader_mem, app_data_mem, app_code_mem;

    if (!$value$plusargs("BOOTLOADER_MEM=%s", bootloader_mem))
      $fatal(1, "missing +BOOTLOADER_MEM");
    if (!$value$plusargs("APP_DATA_MEM=%s", app_data_mem))
      $fatal(1, "missing +APP_DATA_MEM");
    if (!$value$plusargs("APP_CODE_MEM=%s", app_code_mem))
      $fatal(1, "missing +APP_CODE_MEM");

    $display("tb_bootloader: bootloader=%s", bootloader_mem);
    $display("tb_bootloader: app_data=%s",   app_data_mem);
    $display("tb_bootloader: app_code=%s",   app_code_mem);

    // Zera a TCM para que tohost comece em 0 (senão o monitor vê X).
    // $readmemh sobrescreve só o que está no arquivo.
    for (int i = 0; i < TCM_BYTES/4; i++) dut.u_tcm.mem[i] = 32'b0;
    $readmemh(bootloader_mem, dut.u_tcm.mem);

    // Carrega .data e conta quantas palavras foram realmente preenchidas.
    for (int i = 0; i < APP_DATA_MAX_WORDS; i++) app_data[i] = 32'hxxxx_xxxx;
    $readmemh(app_data_mem, app_data);
    data_words = 0;
    for (int i = 0; i < APP_DATA_MAX_WORDS; i++)
      if (app_data[i] !== 32'hxxxx_xxxx) data_words = i + 1;

    for (int i = 0; i < APP_CODE_MAX_WORDS; i++) app_code[i] = 32'hxxxx_xxxx;
    $readmemh(app_code_mem, app_code);
    code_words = 0;
    for (int i = 0; i < APP_CODE_MAX_WORDS; i++)
      if (app_code[i] !== 32'hxxxx_xxxx) code_words = i + 1;

    if (code_words == 0) $fatal(1, "empty app code image");
    $display("tb_bootloader: data=%0d words, code=%0d words",
             data_words, code_words);
  end

  // ---- Bit-bang UART (8N1, LSB primeiro) ---------------------------------
  task automatic uart_send_byte(input logic [7:0] b);
    uart_rx = 1'b0;                              // start
    repeat (BAUD_DIV) @(posedge clk);
    for (int i = 0; i < 8; i++) begin            // 8 data bits
      uart_rx = b[i];
      repeat (BAUD_DIV) @(posedge clk);
    end
    uart_rx = 1'b1;                              // stop
    repeat (BAUD_DIV) @(posedge clk);
  endtask

  task automatic uart_send_word(input logic [31:0] w);
    uart_send_byte(w[7:0]);                      // little-endian
    uart_send_byte(w[15:8]);
    uart_send_byte(w[23:16]);
    uart_send_byte(w[31:24]);
  endtask

  // ---- Monitor de trace ---------------------------------------------------
  logic        app_seen  = 1'b0;
  logic        trap_seen = 1'b0;
  logic [31:0] last_pc   = 32'hxxxx_xxxx;

  always @(posedge clk) begin
    if (!rst && tb_trace_valid) begin
      last_pc <= tb_trace_pc;                    // sempre atualiza

      if (!app_seen && tb_trace_pc >= 32'h0000_8000) begin
        $display("tb_bootloader: app entered at PC=%08x (cycle %0d)",
                 tb_trace_pc, $time/10);
        app_seen <= 1'b1;
      end

      if (!trap_seen && tb_trace_trap) begin
        $display("tb_bootloader: TRAP pc=%08x cause=%0d (cycle %0d)",
                 tb_trace_pc, tb_trace_cause, $time/10);
        trap_seen <= 1'b1;
      end
    end
  end

  // ---- Monitor de tohost --------------------------------------------------
  always @(posedge clk) begin
    if (!rst) begin
      logic [31:0] th;
      th = dut.u_tcm.mem[TOHOST_WORD];

      if (th == 32'h0000_0001) begin
        $display("tb_bootloader: PASS (cycle %0d)", $time/10);
        $finish;
      end
      if (th !== 32'h0 && th !== 32'hxxxx_xxxx) begin
        $fatal(1, "FAIL: tohost = %08x (code = %0d)", th, th >> 1);
      end
    end
  end

  // ---- Driver de protocolo ------------------------------------------------
  initial begin
    clk     = 1'b0;
    rst     = 1'b1;
    uart_rx = 1'b1;                              // idle = 1

    repeat (4) @(posedge clk);
    rst = 1'b0;
    // 500 ciclos para crt0 + bootloader entrarem no loop de polling.
    repeat (500) @(posedge clk);

    $display("tb_bootloader: sending protocol");
    uart_send_word(32'(data_words));
    for (int i = 0; i < data_words; i++) uart_send_word(app_data[i]);
    uart_send_word(32'(code_words));
    for (int i = 0; i < code_words; i++) uart_send_word(app_code[i]);

    repeat (APP_TIMEOUT_CYCLES) @(posedge clk);
    $fatal(1, "timeout: app never wrote PASS to tohost (last_pc=%08x, app_seen=%0b, trap_seen=%0b)",
       last_pc, app_seen, trap_seen);
  end
endmodule
