// clk_gen.v - Makes the system clock from the 100 MHz oscillator of the board
//
// On the FPGA this is the clock manager (MMCM): 100 MHz x 10 / DIVIDE.
//     DIVIDE = 20 -> 50 MHz (default), 40 -> 25 MHz, 10 -> 100 MHz
//
// QuestaSim and Icarus Verilog do not know the Xilinx primitives. For them the
// macro GENERIC_CLOCK selects a plain clock divider with the same frequency.
module clk_gen #(
    parameter DIVIDE = 20
) (
    input  wire clk100,
    output wire clk,
    output wire locked                // 1 = the clock is stable
);
`ifdef GENERIC_CLOCK
    localparam HALF = DIVIDE / 20;    // clk100 cycles per half period (DIVIDE must be 20 or 40)
    reg       q   = 1'b0;
    reg [3:0] n   = 4'd0;
    reg [3:0] up  = 4'd0;
    always @(posedge clk100) begin
        if (n == HALF - 1) begin
            n <= 4'd0;
            q <= ~q;
        end else begin
            n <= n + 4'd1;
        end
        if (up != 4'hF) up <= up + 4'd1;
    end
    assign clk    = q;
    assign locked = (up == 4'hF);
`else
    wire clk_mmcm, fb;
    MMCME2_BASE #(
        .CLKIN1_PERIOD   (10.000),
        .CLKFBOUT_MULT_F (10.000),    // VCO = 1000 MHz
        .DIVCLK_DIVIDE   (1),
        .CLKOUT0_DIVIDE_F(DIVIDE)
    ) u_mmcm (
        .CLKIN1(clk100), .CLKFBIN(fb), .CLKFBOUT(fb), .CLKFBOUTB(),
        .CLKOUT0(clk_mmcm), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(),
        .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG u_bufg (.I(clk_mmcm), .O(clk));
`endif
endmodule
