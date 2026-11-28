// NOTE: claude generated
// Testbench for top.v
//
// - "PC": sends bytes into uart_txd_in (8N1, LSB first)
// - "LCD": a model of the HD44780 bus on ck_io. It answers busy flag reads
//   (busy for the first few reads after every write, to exercise the polling loop)
//   and logs every write as either a command (RS=0) or a character (RS=1).
// At the end the logged writes are compared against the expected sequence.
module top_tb;
  reg clk = 0;
  always #1 clk <= ~clk;  // 1 clk period = 2 time units

  localparam CLK_FREQ = 100_000_000;
  localparam BAUD_RATE = 115_200;  // must match top.v
  localparam BIT_TIME = 2 * (CLK_FREQ / BAUD_RATE);  // in time units

  // ---------------------------------------------------------------------------
  // DUT
  // ---------------------------------------------------------------------------
  reg  [ 3:0] btn = 0;
  reg         uart_txd_in = 1;  // idle high
  wire        uart_rxd_out;
  wire [10:0] io;

  top DUT (
      .CLK100MHZ(clk),
      .sw(4'b0),
      .btn(btn),
      .uart_txd_in(uart_txd_in),
      .uart_rxd_out(uart_rxd_out),
      .ck_io(io),
      .led()
  );

  // ---------------------------------------------------------------------------
  // LCD model
  // NOTE: top.v connects the data bus reversed: D[7] is io[0], D[0] is io[7]
  // ---------------------------------------------------------------------------
  wire RW = io[8];
  wire RS = io[9];
  wire E = io[10];
  wire [7:0] D = {io[0], io[1], io[2], io[3], io[4], io[5], io[6], io[7]};

  localparam BUSY_READS = 2;  // report busy this many times after every write
  integer busy_reads_left = 0;
  wire    busy = busy_reads_left > 0;

  // drive the bus only while the FPGA is reading (RW=1, E=1)
  wire    lcd_drive = RW && E;
  assign io[0]   = lcd_drive ? busy : 1'bz;  // D7 = busy flag
  assign io[7:1] = lcd_drive ? 7'b0 : 7'bz;  // address counter, unused

  always @(negedge E) begin
    if ($time == 0) begin
      // E going x -> 0 at startup, not a real transaction
    end else if (RW) begin
      if (busy_reads_left > 0) busy_reads_left = busy_reads_left - 1;
    end else begin
      log_write(RS ? 1'b0 : 1'b1, D);
      busy_reads_left = BUSY_READS;
    end
  end

  // ---------------------------------------------------------------------------
  // write log and expected sequence: {is_cmd, byte}
  // ---------------------------------------------------------------------------
  localparam MAX_WRITES = 64;
  reg [8:0] got[0:MAX_WRITES-1];
  reg [8:0] expected[0:MAX_WRITES-1];
  integer n_got = 0;
  integer n_expected = 0;

  task log_write(input is_cmd, input [7:0] b);
    begin
      if (is_cmd) $display("[%8t] LCD command: 0x%h", $time, b);
      else $display("[%8t] LCD char:    0x%h '%c'", $time, b, b);
      if (n_got < MAX_WRITES) got[n_got] = {is_cmd, b};
      n_got = n_got + 1;
    end
  endtask

  task expect_cmd(input [7:0] b);
    begin
      expected[n_expected] = {1'b1, b};
      n_expected = n_expected + 1;
    end
  endtask

  task expect_str(input [8*16-1:0] s);  // zero bytes (left padding) are skipped
    integer k;
    begin
      for (k = 15; k >= 0; k = k - 1)
      if (s[8*k+:8] != 0) begin
        expected[n_expected] = {1'b0, s[8*k+:8]};
        n_expected = n_expected + 1;
      end
    end
  endtask

  // ---------------------------------------------------------------------------
  // PC side: transmitter
  // ---------------------------------------------------------------------------
  task send_byte(input [7:0] b);
    integer k;
    begin
      $display("[%8t] PC sending:  0x%h", $time, b);
      uart_txd_in = 0;  // start bit
      #BIT_TIME;
      for (k = 0; k < 8; k = k + 1) begin
        uart_txd_in = b[k];
        #BIT_TIME;
      end
      uart_txd_in = 1;  // stop bit
      #BIT_TIME;
    end
  endtask

  task send_str(input [8*16-1:0] s);
    integer k;
    begin
      for (k = 15; k >= 0; k = k - 1) if (s[8*k+:8] != 0) send_byte(s[8*k+:8]);
    end
  endtask

  // ---------------------------------------------------------------------------
  // stimulus
  // ---------------------------------------------------------------------------
  integer i;
  integer errors = 0;
  integer timeout;
  initial begin
    $dumpfile("top_tb.vcd");
    $dumpvars(0, top_tb);

    // LCD_init sequence and the baud rate message
    expect_cmd(8'h01);
    expect_cmd(8'h0F);
    expect_cmd(8'h38);
    expect_str("115200 Bd");

    #(10 * BIT_TIME);

    // plain characters
    send_str("Hi");
    expect_str("Hi");

    // 0xCC prefix: the next byte is an LCD command (0xC0 = move to line 2)
    send_byte(8'hCC);
    send_byte(8'hC0);
    expect_cmd(8'hC0);

    send_str("ok");
    expect_str("ok");

    // wait until every expected write has arrived (or time out)
    timeout = 0;
    while (n_got < n_expected && timeout < 1000) begin
      #(BIT_TIME);
      timeout = timeout + 1;
    end
    #(10 * BIT_TIME);  // catch any extra writes

    if (n_got != n_expected) begin
      $display("expected %0d LCD writes, got %0d", n_expected, n_got);
      errors = errors + 1;
    end
    for (i = 0; i < n_expected && i < n_got; i = i + 1)
    if (got[i] !== expected[i]) begin
      $display("write %0d: expected %s 0x%h, got %s 0x%h", i, expected[i][8] ? "cmd " : "char",
               expected[i][7:0], got[i][8] ? "cmd " : "char", got[i][7:0]);
      errors = errors + 1;
    end

    if (errors == 0) $display("PASS");
    else $display("FAIL: %0d error(s)", errors);
    $finish;
  end
endmodule
