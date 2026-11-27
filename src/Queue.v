module Queue #(
    parameter SIZE = 32,
    parameter DATA_WIDTH = 8
) (
    input                         enqueue_clk,
    input                         dequeue_clk,
    input      [  DATA_WIDTH-1:0] enqueue_in,
    input                         enqueue,
    input                         dequeue,
    output reg [  DATA_WIDTH-1:0] dequeue_out,
    output     [$clog2(SIZE)-1:0] count,
    output                        non_empty,
    output                        full
);
  reg [  DATA_WIDTH-1:0] queue         [SIZE-1:0];
  reg [$clog2(SIZE)-1:0] enqueue_i = 0;
  reg [$clog2(SIZE)-1:0] dequeue_i = 0;
  assign non_empty = enqueue_i != dequeue_i;
  assign full = (enqueue_i + 1) % SIZE == dequeue_i;
  assign count = (enqueue_i - dequeue_i) % SIZE;

  always @(posedge enqueue_clk) begin
    if (enqueue) begin
      if (full) $display("[%5t] Queue is full!", $time);
      else begin
        queue[enqueue_i] <= enqueue_in;
        enqueue_i <= (enqueue_i + 1) % SIZE;
      end
    end
  end
  always @(posedge dequeue_clk) begin
    dequeue_out <= {(DATA_WIDTH - 1) {1'bz}};
    if (dequeue) begin
      if (!non_empty) $display("[%5t] Queue is empty!", $time);
      else begin
        dequeue_out <= queue[dequeue_i];
        dequeue_i   <= (dequeue_i + 1) % SIZE;
      end
    end
  end
endmodule
