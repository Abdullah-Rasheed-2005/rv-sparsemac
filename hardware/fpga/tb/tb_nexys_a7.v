// tb_nexys_a7.v - Testbench for the complete board design
//
// It uses only the pins of the board: it gives the 100 MHz clock, releases the
// reset button, reads the serial line like a terminal program and watches the
// LEDs. So the same file works for the RTL, for the synthesized netlist and for
// the placed and routed design with real delays.
//
// Short run (default): stops after STOP_IMAGES images (3) and checks that no
//     result differs from its golden value. Good for looking at waveforms.
// Full run (-DFULL_RUN): waits until the firmware ends and needs the PASS LED.
//
// The macro RTL_SIM makes the serial port fast (4 clocks per bit) to save time. A
// netlist has the real speed built in, so there the macro must not be set.
//
// The macro NO_FINISH leaves out the $finish after a PASS. The Vivado window hangs on
// $finish (it tries to open a source file), so vivado/sim.tcl runs for a fixed time.
`timescale 1ns/1ps
`ifndef STOP_IMAGES
  `define STOP_IMAGES 3
`endif
module tb_nexys_a7;
`ifdef RTL_SIM
    localparam CPB = 4;
`else
    localparam CPB = 434;
`endif
    localparam real BIT_NS = CPB * 20.0;          // 50 MHz system clock

    reg         clk100 = 1'b0;
    reg         resetn = 1'b0;
    wire        txd;
    wire [15:0] led;
    wire [6:0]  seg;
    wire        dp;
    wire [7:0]  an;

    always #5 clk100 = ~clk100;

    nexys_a7_top
`ifdef RTL_SIM
        #(.CLKS_PER_BIT(CPB))
`endif
    dut (
        .clk100mhz(clk100), .cpu_resetn(resetn), .uart_rxd_out(txd),
        .led(led), .seg(seg), .dp(dp), .an(an)
    );

    initial begin
        #500 resetn = 1'b1;
    end

    // ---------------- serial receiver ----------------
    reg [7:0] ch;
    integer   b;
    always @(negedge txd) begin
        #(BIT_NS * 1.5);                          // middle of data bit 0
        for (b = 0; b < 8; b = b + 1) begin
            ch[b] = txd;
            #(BIT_NS);
        end
        $write("%c", ch);                         // we are in the stop bit now
    end

    // ---------------- check ----------------
    task finish_with(input ok);
        begin
            $display("\nimages finished: %0d, wrong result LED: %b, trap LED: %b, time: %0.3f ms",
                     led[15:8], led[4], led[3], $realtime / 1.0e6);
            if (ok) begin
                $display("PASS: the board design matches the golden values");
            end else begin
                $display("FAILED: the board design is wrong");
                $fatal(1, "tb_nexys_a7 failed");
            end
`ifndef NO_FINISH
            $finish;
`endif
        end
    endtask

    always @(led) begin
        if (resetn && $realtime > 6000.0) begin
            if (led[3] === 1'b1 || led[4] === 1'b1) finish_with(1'b0);
`ifdef FULL_RUN
            if (led[1] === 1'b1) begin
                #(BIT_NS * 12);                   // let the last character finish
                finish_with(led[2] === 1'b1);
            end
`else
            if (led[15:8] === `STOP_IMAGES) finish_with(1'b1);
`endif
        end
    end

    // ---------------- safety net ----------------
    initial begin
`ifdef FULL_RUN
        #2000000000;
`else
        #20000000;                                // 20 ms = 1 million clock cycles
`endif
        $display("\nFAILED: timeout, led = %b", led);
        $fatal(1, "tb_nexys_a7 timed out");
    end
endmodule
