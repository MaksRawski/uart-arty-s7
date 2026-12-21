// initalizes lcd on rising edge of lcd_init and sets lcd_ready once it's initialized
module LCD_init (
    input CLK100MHZ,
    input lcd_init,
    output reg lcd_enable = 0,
    output reg lcd_cmdMode = 1,
    output reg [7:0] lcd_data = 8'b0,
    output reg init_done = 0
);
  reg [2:0] lcd_init_state = 3'b0;
  reg lcd_init_old = 0;
  always @(posedge CLK100MHZ) begin
    lcd_init_old <= lcd_init;

    if (lcd_init) lcd_init_state <= 0;
    else
      case (lcd_init_state)
        0: begin
          lcd_enable   <= 0;
          init_done    <= 0;
          lcd_init_state <= 1;
        end
        1: begin
          lcd_cmdMode <= 1;
          lcd_enable <= 1;
          lcd_data <= 8'h01;
          lcd_init_state <= 2;
        end
        2: begin
          lcd_data <= 8'h0F;
          lcd_init_state <= 3;
        end
        3: begin
          lcd_data <= 8'h38;
          lcd_init_state <= 4;
        end
        4: begin
          lcd_enable <= 0;
          init_done  <= 1;
        end
      endcase
  end
endmodule
