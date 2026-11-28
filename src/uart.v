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
module uart #(
    parameter BAUD_RATE = 9600,
    parameter FIFO_SIZE = 16,
    parameter WORD_SIZE = 8,
    // parameter PARITY_BIT = 0,  // 0 - disabled, 1 - odd, 2 - even
    parameter OVERSAMPLING = 16
) (
    // clock
    input CLK100MHZ,

    // uart wires
    input uart_txd_in,
    output reg uart_rxd_out,

    // queue, enqueue to send and dequeue to receive
    input enqueue_clk,
    input dequeue_clk,
    input enqueue,
    input [WORD_SIZE-1:0] enqueue_in,
    input dequeue,
    output [WORD_SIZE-1:0] dequeue_out,
    output recv_queue_non_empty,
    output recv_queue_full,
    output [$clog2(FIFO_SIZE)-1:0] recv_queue_count
);

  reg        oversampled_bit_rate_clk = 0;
  reg [26:0] oversampled_bit_rate_clk_counter = 0;
  always @(posedge CLK100MHZ) begin
    oversampled_bit_rate_clk_counter = oversampled_bit_rate_clk_counter + 1;
    if (oversampled_bit_rate_clk_counter >= (100_000_000 / BAUD_RATE / 2 / OVERSAMPLING)) begin
      oversampled_bit_rate_clk <= ~oversampled_bit_rate_clk;
      oversampled_bit_rate_clk_counter = 0;
    end
  end

  reg        bit_rate_clk = 0;
  reg [26:0] bit_rate_clk_counter = 0;
  always @(posedge CLK100MHZ) begin
    bit_rate_clk_counter = bit_rate_clk_counter + 1;
    if (bit_rate_clk_counter >= (100_000_000 / BAUD_RATE / 2)) begin
      bit_rate_clk <= ~bit_rate_clk;
      bit_rate_clk_counter = 0;
    end
  end

  // TRANSMIT TO PC
  reg transmit_dequeue;
  wire [WORD_SIZE-1:0] transmit_dequeue_out;

  Queue #(
      .SIZE(FIFO_SIZE),
      .DATA_WIDTH(WORD_SIZE)
  ) transmit_queue (
      .enqueue_clk(CLK100MHZ),
      .dequeue_clk(bit_rate_clk),
      .enqueue_in(enqueue_in),
      .enqueue(enqueue),
      .dequeue(transmit_dequeue),
      .dequeue_out(transmit_dequeue_out),
      .non_empty(transmit_queue_non_empty),
      .full(transmit_queue_full),
      .count(transmit_queue_count)
  );

  reg [1:0] transmit_state = 0;
  reg [WORD_SIZE-1:0] transmit_character;
  reg [$clog2(WORD_SIZE):0] transmit_character_i = 0;

  always @(posedge bit_rate_clk) begin
    transmit_dequeue <= 0;
    uart_rxd_out <= 1;
    case (transmit_state)
      0: begin  // idle
        if (transmit_queue_non_empty) begin
          transmit_dequeue <= 1;
          transmit_state   <= 1;
        end
      end
      1: begin  // wait for dequeue, send start bit
        uart_rxd_out   <= 0;
        transmit_state <= 2;
      end
      2: begin  // send bits
        if (transmit_character_i == 0) begin
          transmit_character <= transmit_dequeue_out;
          uart_rxd_out <= transmit_dequeue_out;
          transmit_character_i <= 1;
        end else if (transmit_character_i < WORD_SIZE) begin
          uart_rxd_out <= transmit_character[transmit_character_i];
          transmit_character_i <= transmit_character_i + 1;
        end else begin
          transmit_character_i <= 0;
          transmit_state <= 0;
        end
      end
    endcase
  end


  // RECEIVE FROM PC
  reg recv_enqueue = 0;
  reg [WORD_SIZE-1:0] recv_enqueue_in;

  Queue #(
      .SIZE(FIFO_SIZE),
      .DATA_WIDTH(WORD_SIZE)
  ) recv_queue (
      .enqueue_clk(oversampled_bit_rate_clk),
      .dequeue_clk(CLK100MHZ),
      .enqueue_in(recv_enqueue_in),
      .enqueue(recv_enqueue),
      .dequeue(dequeue),
      .dequeue_out(dequeue_out),
      .non_empty(recv_queue_non_empty),
      .full(recv_queue_full),
      .count(recv_queue_count)
  );

  reg [           WORD_SIZE-1:0] recv_character = 0;
  reg [     $clog2(WORD_SIZE):0] recv_character_i = 0;

  reg [                     1:0] recv_state = 0;
  reg                            uart_txd_in_prev;

  reg                            oversampling_uart_txd_in_prev;
  reg [$clog2(OVERSAMPLING)-1:0] oversampling_clk_offset;
  reg [$clog2(OVERSAMPLING)-1:0] oversampling_clk_offset_i = 0;


  always @(posedge oversampled_bit_rate_clk) begin
    oversampling_uart_txd_in_prev <= uart_txd_in;
    oversampling_clk_offset_i <= oversampling_clk_offset_i + 1;

    recv_enqueue <= 0;
    case (recv_state)
      0: begin  // idle
        if (uart_txd_in == 1'b0 && oversampling_uart_txd_in_prev == 1'b1) begin // if falling edge of a start bit
          oversampling_clk_offset <= (oversampling_clk_offset_i + OVERSAMPLING / 2) % OVERSAMPLING;
        end else if (oversampling_clk_offset == oversampling_clk_offset_i && uart_txd_in == 1'b0) begin  // wait till the end of start bit
          recv_state <= 1;
        end
      end
      1: begin  // data bits
        if (oversampling_clk_offset == oversampling_clk_offset_i) begin  // sync phase
          if (recv_character_i == WORD_SIZE) begin
            recv_state <= 0;
            recv_character_i <= 0;
            recv_enqueue <= 1;
            // NOTE: wrong parity should probably set framing error, but it would also be nice if we could determine
            // which character was wrong however that seems too complex for now
            // if (PARITY_BIT == 0 || (recv_character % 2) == (PARITY_BIT % 2))
            recv_enqueue_in <= recv_character;
          end else begin
            // NOTE: assuming least to most significant bit ordering
            recv_character[recv_character_i] <= uart_txd_in;
            recv_character_i <= recv_character_i + 1;
          end
        end
      end
    endcase
  end
endmodule
