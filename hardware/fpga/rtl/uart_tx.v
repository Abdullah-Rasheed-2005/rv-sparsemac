// uart_tx.v - Serial transmitter, 8 data bits, no parity, 1 stop bit
//
// 'ready' is high when a new byte can be taken. A byte is taken in a cycle where
// 'valid' and 'ready' are both high. It goes out start bit first (0), then the
// data bits from bit 0 to bit 7, then the stop bit (1).
module uart_tx #(
    parameter CLKS_PER_BIT = 434      // clock frequency / baud rate
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       valid,
    input  wire [7:0] data,
    output wire       ready,
    output wire       tx
);
    reg [15:0] div;                   // clock cycles left in the current bit
    reg [3:0]  bits;                  // bits left to send, 0 = idle
    reg [9:0]  sh;                    // stop bit, data, start bit; bit 0 is on the line

    assign ready = (bits == 4'd0);
    assign tx    = sh[0];

    always @(posedge clk) begin
        if (rst) begin
            div  <= 16'd0;
            bits <= 4'd0;
            sh   <= 10'h3FF;          // the idle line is 1
        end else if (ready) begin
            if (valid) begin
                sh   <= {1'b1, data, 1'b0};
                bits <= 4'd10;
                div  <= CLKS_PER_BIT - 1;
            end
        end else if (div != 16'd0) begin
            div <= div - 16'd1;
        end else begin
            sh   <= {1'b1, sh[9:1]};
            bits <= bits - 4'd1;
            div  <= CLKS_PER_BIT - 1;
        end
    end
endmodule
