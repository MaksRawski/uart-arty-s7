// Prints str (up to 16 characters) to the LCD, first character in the top byte.
// Shorter strings are zero-padded on the left (Verilog does this automatically
// when assigning a string literal to a wider reg) and zero bytes are skipped.
module LCD_string (
    input CLK100MHZ,
    input enable,
    input [8*16-1:0] str,
    output reg lcd_enable = 0,
    output reg lcd_cmdMode = 0,
    output reg [7:0] lcd_data,
    output reg done = 0
);
  reg  [4:0] i = 0;
  wire [7:0] c = str[8*(15-i)+:8];

  always @(posedge CLK100MHZ) begin
    lcd_enable <= 0;
    if (!enable) begin
      i    <= 0;
      done <= 0;
    end else if (i != 16) begin
      if (c != 8'h00) begin  // skip zero padding
        lcd_data   <= c;
        lcd_enable <= 1;
      end
      i <= i + 1;
    end else begin
      done <= 1;
    end
  end
endmodule
