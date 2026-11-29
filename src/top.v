module top (
    input CLK100MHZ,
    input [3:0] sw,
    input [3:0] btn,
    input uart_txd_in,
    output uart_rxd_out,
    inout [10:0] ck_io,
    output [3:0] led
);
  wire       lcd_enable;
  wire       lcd_cmdMode;
  wire [7:0] lcd_data;

  wire       lcd_init_enable;
  wire       lcd_init_cmdMode;
  wire [7:0] lcd_init_data;
  wire       lcd_init_done;

  wire       lcd_work_enable;
  wire       lcd_work_cmdMode;
  wire [7:0] lcd_work_data;


  assign lcd_enable = lcd_init_done ? lcd_work_enable : lcd_init_enable;
  assign lcd_cmdMode = lcd_init_done ? lcd_work_cmdMode : lcd_init_cmdMode;
  assign lcd_data    = lcd_init_done ? lcd_work_data    : lcd_init_data;

  wire clk = CLK100MHZ;

  wire recv_queue_non_empty;
  wire string_printed;

  HD44780U #(
      .QUEUE_SIZE(64)
  ) HD44780U_inst (
      .CLK100MHZ(clk),
      .enable(lcd_enable),
      .cmdMode(lcd_cmdMode),
      .data(lcd_data),
      .D({ck_io[0], ck_io[1], ck_io[2], ck_io[3], ck_io[4], ck_io[5], ck_io[6], ck_io[7]}),
      .E(ck_io[10]),
      .RS(ck_io[9]),
      .RW(ck_io[8])
  );

  localparam BAUD_RATE = 115200;
  reg        uart_enqueue;
  reg  [7:0] uart_enqueue_in;
  reg        uart_dequeue;
  wire [7:0] uart_dequeue_out;
  uart #(
      .BAUD_RATE(BAUD_RATE)
  ) uart_inst (
      // clock
      .CLK100MHZ(CLK100MHZ),

      // uart wires
      .uart_txd_in (uart_txd_in),
      .uart_rxd_out(uart_rxd_out),

      // queue, enqueue to send and dequeue to receive
      .enqueue_clk(CLK100MHZ),
      .dequeue_clk(CLK100MHZ),
      .enqueue(uart_enqueue),
      .enqueue_in(uart_enqueue_in),
      .dequeue(uart_dequeue),
      .dequeue_out(uart_dequeue_out),
      .recv_queue_non_empty(recv_queue_non_empty),
      .recv_queue_full(),
      .recv_queue_count()
  );

  LCD_init LCD_init_inst (
      .CLK100MHZ(clk),
      .lcd_init (btn[0]),

      .lcd_enable(lcd_init_enable),
      .lcd_cmdMode(lcd_init_cmdMode),
      .lcd_data(lcd_init_data),
      .init_done(lcd_init_done)
  );

  wire lcd_string_enable;
  wire lcd_string_cmdMode;
  wire [7:0] lcd_string_data;

  reg lcd_uart_enable = 0;
  reg lcd_uart_cmdMode = 0;
  reg [7:0] lcd_uart_data;

  assign lcd_work_enable = string_printed ? lcd_uart_enable : lcd_string_enable;
  assign lcd_work_cmdMode = string_printed ? lcd_uart_cmdMode : lcd_string_cmdMode;
  assign lcd_work_data = string_printed ? lcd_uart_data : lcd_string_data;


  // converts a non-negative integer to a right-aligned decimal string, zero-padded on the left
  function [8*16-1:0] itoa(input integer value);
    integer k;
    integer v;
    begin
      itoa = 0;
      v = value;
      for (k = 0; k < 16; k = k + 1) begin
        if (k == 0 || v != 0) begin  // k == 0 so that 0 prints as "0"
          itoa[8*k+:8] = "0" + v % 10;
          v = v / 10;
        end
      end
    end
  endfunction

  function [7:0] ascii_to_lcd_commands(input [7:0] char);
    begin
      case (char)
        8'h7F:   ascii_to_lcd_commands = 8'b0001_0000;  // backspace, moves cursor back
        8'h0A:   ascii_to_lcd_commands = 8'b0000_0001;  // newline, clears screen
        8'h0D:   ascii_to_lcd_commands = 8'b0000_0001;  // carriage return, clears screen
        default: ascii_to_lcd_commands = 0;
      endcase
    end
  endfunction

  reg [8*16-1:0] lcd_string_str = {itoa(BAUD_RATE), " Bd"};

  LCD_string LCD_baud_rate (
      .CLK100MHZ(clk),
      .enable(lcd_init_done),
      .str(lcd_string_str),

      .lcd_enable(lcd_string_enable),
      .lcd_cmdMode(lcd_string_cmdMode),
      .lcd_data(lcd_string_data),
      .done(string_printed)
  );

  reg cmdMode = 0;
  reg [1:0] uart_printer_state = 0;
  always @(posedge CLK100MHZ) begin
    uart_dequeue <= 0;
    uart_enqueue <= 0;
    lcd_uart_enable <= 0;
    case (uart_printer_state)
      0: begin  // wait for previous lcd prints to finish and for uart data to arrive
        if (string_printed && recv_queue_non_empty) begin
          uart_dequeue <= 1;
          uart_printer_state <= 1;
        end
      end
      1: begin  // waiting for dequeue
        uart_dequeue <= 0;
        uart_printer_state <= 2;
      end
      2: begin  // prepare lcd inputs for the received character
        // if special character \xCC is sent then next character is an lcd command
        if (!cmdMode && uart_dequeue_out == 8'hCC) begin
          // don't send anything, wait for the command byte to arrive
          cmdMode <= 1;
          uart_printer_state <= 0;
        end else if (ascii_to_lcd_commands(uart_dequeue_out) != 0) begin
          lcd_uart_cmdMode <= 1;
          lcd_uart_data <= ascii_to_lcd_commands(uart_dequeue_out);
          uart_printer_state <= 3;
        end else begin
          lcd_uart_cmdMode <= cmdMode;
          cmdMode <= 0;
          lcd_uart_data <= uart_dequeue_out;
          uart_enqueue_in <= uart_dequeue_out;
          uart_enqueue <= 1;
          uart_printer_state <= 3;
        end
      end
      3: begin  // send character
        lcd_uart_enable <= 1;
        uart_printer_state <= 0;
      end
    endcase
  end

endmodule
