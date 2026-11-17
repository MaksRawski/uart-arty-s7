// Asynchronous "driver" for the HD44780U LCD.
// Async in the sense that instructions can be pushed at 100MHZ rate and this module will handle busy flag waiting.
//
// Pins on the LCD and their connections to FPGA and the HD44780U module below:
// LCD:  | VSS | VDD |     V0      |  RS |  RW |  E |  D[0-7] |  A  |  K  |
// FPGA: | GND | 5V0 | POT 10K GND | .RS | .RW | .E |    .D   | 5V0 | GND |
//
// MIT License
//
// Copyright (c) 2026 Maksymilian Rawski
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
//
module Queue #(
    parameter SIZE = 40,
    parameter DATA_WIDTH = 9
) (
    input                       enqueue_clk,
    input                       dequeue_clk,
    input      [DATA_WIDTH-1:0] data,         // MSB is cmdMode
    input                       enqueue,
    input                       dequeue,
    output reg [DATA_WIDTH-1:0] out,
    output                      non_empty,
    output                      full
);
  reg [  DATA_WIDTH-1:0] queue         [SIZE-1:0];
  reg [$clog2(SIZE)-1:0] enqueue_i = 0;
  reg [$clog2(SIZE)-1:0] dequeue_i = 0;
  assign non_empty = enqueue_i != dequeue_i;
  assign full = (enqueue_i + 1) % SIZE == dequeue_i;

  always @(posedge enqueue_clk) begin
    if (enqueue) begin
      if (full) $display("Queue is full!");
      else begin
        // $display("[%6t] Enqueuing: %9b", $time, data);
        queue[enqueue_i] <= data;
        enqueue_i <= (enqueue_i + 1) % SIZE;
      end
    end
  end
  always @(posedge dequeue_clk) begin
    // $display("enqueue_i = %d, dequeue_i", enqueue_i, dequeue_i);
    out <= {(DATA_WIDTH - 1) {1'bz}};
    if (dequeue) begin
      if (!non_empty) $display("Queue is empty!");
      else begin
        out <= queue[dequeue_i];
        dequeue_i <= (dequeue_i + 1) % SIZE;
        // $display("[%6t] Dequeuing: %9b", $time, out);
      end
    end
  end
endmodule

module HD44780U #(
    parameter QUEUE_SIZE = 40
) (
    input            CLK100MHZ,
    input            enable,
    input            cmdMode,
    input      [7:0] data,
    inout      [7:0] D,
    output           queue_full,
    output reg       E = 0,
    output reg       RS = 1,      // 0 - instruction, 1 - data
    output reg       RW = 0       // 0 - write, 1 - read
);
  // wire lcd_clk = CLK100MHZ;
  // 200khz clk
  reg lcd_clk = 0;
  reg [31:0] counter = 32'b0;
  always @(posedge CLK100MHZ) begin
    counter = counter + 1;
    if (counter == 250) begin
      counter <= 0;
      lcd_clk <= ~lcd_clk;
    end
  end


  reg D_write = 0;
  reg [7:0] D_data = 8'b0;
  assign D = D_write ? D_data : 8'bz;

  wire [8:0] queue_out;
  wire       queue_non_empty;
  reg        queue_dequeue = 0;


  Queue #(
      .SIZE(QUEUE_SIZE)
  ) LCDCommandQueue (
      .enqueue_clk(CLK100MHZ),
      .dequeue_clk(lcd_clk),
      .data({cmdMode, data}),
      .enqueue(enable),
      .dequeue(queue_dequeue),
      .out(queue_out),
      .non_empty(queue_non_empty),
      .full(queue_full)
  );


  reg [2:0] state = 3'b000;
  reg [8:0] dequeued_value;

  always @(posedge lcd_clk) begin
    case (state)
      // check queue state, if can dequeue do so
      0: begin
        E <= 0;
        if (queue_non_empty) begin
          queue_dequeue <= 1;
          state <= 1;
        end
      end
      // wait once lcd_clk cycle before reading dequeued_value
      1: begin
        queue_dequeue <= 0;
        state <= 2;
      end
      // read dequeued_value
      2: begin
        dequeued_value <= queue_out;
        state <= 3;
      end
      // prepare inputs for busy flag check
      3: begin
        RW <= 1;
        RS <= 0;
        D_write <= 0;
        state <= 4;
      end
      // enable - send busy flag read command
      4: begin
        E <= 1;
        state <= 5;
      end
      // read busy flag
      5: begin
        E <= 0;
        if (D[7]) state <= 3;
        else state <= 6;
      end
      // prepare inputs to write dequeued value
      6: begin
        RW <= 0;
        RS <= ~dequeued_value[8];  // NOTE: inverting as "cmdMode" is RS = 0
        D_write <= 1;
        D_data <= dequeued_value[7:0];
        state <= 7;
        if (dequeued_value[8]) $display("LCD COMMAND: %2x", dequeued_value[7:0]);
        // else $write("%c", dequeued_value[7:0]);
        else $display("LCD: %c", dequeued_value[7:0]);
      end
      // enable - send dequeued_value instruction to lcd
      7: begin
        E <= 1;
        state <= 0;
      end
      default: state <= 0;
    endcase
  end
endmodule
