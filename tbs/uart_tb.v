// NOTE: obviously claude generated
// Echo test for the uart module.
//
// The testbench plays two roles:
//   - "PC": serially sends a string into uart_txd_in (8N1) and decodes whatever
//     comes back on uart_rxd_out
//   - "echo program": a small FSM on the FPGA side that dequeues every received
//     byte and enqueues it straight back to be transmitted
// At the end the received string is compared against the sent one.
module uart_tb;
  reg clk = 0;
  always #1 clk <= ~clk;  // 1 clk period = 2 time units

  localparam CLK_FREQ = 100_000_000;
  localparam BAUD_RATE = 115_200;
  localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
  localparam BIT_TIME = 2 * CLKS_PER_BIT;  // in time units

  localparam MSG_LEN = 6;
  reg  [MSG_LEN*8-1:0] msg = "Hello!";

  // ---------------------------------------------------------------------------
  // DUT
  // ---------------------------------------------------------------------------
  reg                  uart_txd_in = 1;  // PC -> FPGA, idle high
  wire                 uart_rxd_out;  // FPGA -> PC

  reg                  enqueue = 0;
  reg  [          7:0] enqueue_in = 0;
  reg                  dequeue = 0;
  wire [          7:0] dequeue_out;
  wire                 queue_non_empty;
  wire                 queue_full;

  uart #(
      .BAUD_RATE (BAUD_RATE),
      .FIFO_SIZE (16),
      .WORD_SIZE (8),
      .PARITY_BIT(0)
  ) uart_inst (
      .CLK100MHZ(clk),
      .uart_txd_in(uart_txd_in),
      .uart_rxd_out(uart_rxd_out),
      .enqueue_clk(clk),
      .dequeue_clk(clk),
      .enqueue(enqueue),
      .enqueue_in(enqueue_in),
      .dequeue(dequeue),
      .dequeue_out(dequeue_out),
      .recv_queue_non_empty(queue_non_empty),
      .recv_queue_full(queue_full)
  );

  // ---------------------------------------------------------------------------
  // echo program: whatever is received gets sent back
  // dequeue_out is registered, so it's valid 2 cycles after asserting dequeue
  // ---------------------------------------------------------------------------
  localparam ECHO_IDLE = 2'd0, ECHO_WAIT = 2'd1, ECHO_SEND = 2'd2;
  reg [1:0] echo_state = ECHO_IDLE;
  always @(posedge clk) begin
    dequeue <= 0;
    enqueue <= 0;
    case (echo_state)
      ECHO_IDLE:
      if (queue_non_empty && !queue_full) begin
        dequeue    <= 1;
        echo_state <= ECHO_WAIT;
      end
      ECHO_WAIT: echo_state <= ECHO_SEND;
      ECHO_SEND: begin
        enqueue_in <= dequeue_out;
        enqueue    <= 1;
        echo_state <= ECHO_IDLE;
      end
      default:   echo_state <= ECHO_IDLE;
    endcase
  end

  // ---------------------------------------------------------------------------
  // PC side: transmitter
  // ---------------------------------------------------------------------------
  task send_byte(input [7:0] b);
    integer k;
    begin
      uart_txd_in = 0;  // start bit
      #BIT_TIME;
      for (k = 0; k < 8; k = k + 1) begin  // data, LSB first
        uart_txd_in = b[k];
        #BIT_TIME;
      end
      uart_txd_in = 1;  // stop bit
      #BIT_TIME;
    end
  endtask

  // ---------------------------------------------------------------------------
  // PC side: receiver
  // ---------------------------------------------------------------------------
  reg [MSG_LEN*8-1:0] received = 0;
  integer rx_count = 0;
  integer errors = 0;

  initial begin : pc_receiver
    integer k;
    reg [7:0] b;
    forever begin
      @(negedge uart_rxd_out);  // start bit
      #(BIT_TIME / 2);  // sample in the middle of each bit
      if (uart_rxd_out !== 0) begin
        $display("[%8t] glitch on uart_rxd_out (start bit not held)", $time);
        errors = errors + 1;
      end else begin
        for (k = 0; k < 8; k = k + 1) begin
          #BIT_TIME;
          b[k] = uart_rxd_out;
        end
        #BIT_TIME;
        if (uart_rxd_out !== 1) begin
          $display("[%8t] framing error: missing stop bit", $time);
          errors = errors + 1;
        end
        $display("[%8t] PC received: 0x%h '%c'", $time, b, b);
        if (rx_count < MSG_LEN) received[8*(MSG_LEN-1-rx_count)+:8] = b;
        rx_count = rx_count + 1;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // stimulus
  // ---------------------------------------------------------------------------
  integer i;
  initial begin
    $dumpfile("uart_tb.vcd");
    $dumpvars(0, uart_tb);

    #(10 * BIT_TIME);  // idle line for a bit

    for (i = MSG_LEN - 1; i >= 0; i = i - 1) begin
      $display("[%8t] PC sending:  0x%h '%c'", $time, msg[8*i+:8], msg[8*i+:8]);
      send_byte(msg[8*i+:8]);
    end

    // wait for the echo of the last byte to arrive (with some slack)
    #(20 * BIT_TIME);

    if (rx_count != MSG_LEN) begin
      $display("expected %0d bytes, got %0d", MSG_LEN, rx_count);
      errors = errors + 1;
    end
    if (received !== msg) begin
      $display("expected \"%s\", got \"%s\"", msg, received);
      errors = errors + 1;
    end

    if (errors == 0) $display("PASS: echoed \"%s\"", received);
    else $display("FAIL: %0d error(s)", errors);
    $finish;
  end

endmodule
