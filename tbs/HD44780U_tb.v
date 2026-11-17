module HD44780U_tb;
  reg        clk = 0;
  reg        enable = 0;
  reg        cmdMode = 0;
  reg  [7:0] data;

  wire       queue_full;
  wire       E;
  wire       RS;  // 0 - instruction, 1 - data
  wire       RW;  // 0 - write, 1 - read

  reg        busy_flag = 0;
  wire [7:0] D = (E && ~RS && RW) ? {busy_flag, 7'b0} : 8'bz;

  HD44780U DUT (
      .CLK100MHZ(clk),
      .enable(enable),
      .cmdMode(cmdMode),
      .data(data),
      .D(D),
      .queue_full(queue_full),
      .E(E),
      .RS(RS),
      .RW(RW)
  );

  always #1 clk <= ~clk;

  // simulation of HD44780U behavior
  always @(negedge E) begin
    if (!RW) begin
      if (^D === 1'bx) $display("[%0t] ERROR: D is undefined while writing: %b", $time, D);
      busy_flag = 1;
      busy_flag <= #9 0;
    end
  end

  initial begin
    $dumpfile("HD44780U_tb.vcd");
    $dumpvars(0, HD44780U_tb);
    enable <= 1;
    data   <= "A";
    #2;
    data <= "B";
    #2;
    data <= "C";
    #2;
    enable <= 0;
    #100000;
    $write("\n");
    $finish;
  end


endmodule
