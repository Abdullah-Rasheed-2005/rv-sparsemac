// nexys_a7_top.v - Top module for the Digilent Nexys A7-100T board
//
// After power-up (or after the red CPU RESET button) the firmware runs once: 100
// MNIST images in five passes, then the software baselines. It prints its report
// on the USB serial port (115200 baud, 8N1).
//
// What the board shows
//   7-segment, running    the last predicted digit on the right
//   7-segment, finished   "PASS" or "FAIL" on the left, wrong results (hex) on the right
//   LED 0                 blinks: the system clock runs
//   LED 1                 the firmware has finished
//   LED 2                 PASS
//   LED 3                 the CPU trapped
//   LED 4                 at least one result differs from its golden value
//   LED 15:8              number of images finished (low 8 bits)
//
// PASS needs three things: the firmware ended with exit code 0 (accelerator and
// software agree), all 5500 results arrived, and all are equal to the golden values.
module nexys_a7_top #(
    parameter CLK_DIVIDE   = 20,      // system clock = 1000 MHz / CLK_DIVIDE = 50 MHz
    parameter CLKS_PER_BIT = 434      // 50 MHz / 115200 baud. Change it together with CLK_DIVIDE.
) (
    input  wire        clk100mhz,
    input  wire        cpu_resetn,    // push button, 0 = pressed
    output wire        uart_rxd_out,  // named from the PC side: this is our transmit wire
    output reg  [15:0] led,
    output wire [6:0]  seg,           // {CG, CF, CE, CD, CC, CB, CA}, active low
    output wire        dp,
    output wire [7:0]  an
);
    wire clk, locked;
    clk_gen #(.DIVIDE(CLK_DIVIDE)) u_clk (.clk100(clk100mhz), .clk(clk), .locked(locked));

    // ---------------- reset ----------------
    // The button and 'locked' do not belong to our clock, so they pass two
    // flip-flops first. The reset is then held for 256 more cycles.
    (* ASYNC_REG = "TRUE" *) reg [1:0] sync = 2'b00;
    reg [8:0] hold = 9'd0;
    reg       rst  = 1'b1;
    always @(posedge clk) begin
        sync <= {sync[0], cpu_resetn && locked};
        if (!sync[1])      hold <= 9'd0;
        else if (!hold[8]) hold <= hold + 9'd1;
        rst <= !hold[8];
    end

    // ---------------- the system ----------------
    wire        exited, exit_ok, trapped, complete;
    wire [15:0] errors;
    wire [8:0]  images;
    wire [3:0]  digit;

    board_soc #(.CLKS_PER_BIT(CLKS_PER_BIT)) soc (
        .clk(clk), .rst(rst), .uart_txd(uart_rxd_out),
        .exited(exited), .exit_ok(exit_ok), .trapped(trapped),
        .errors(errors), .complete(complete), .images(images), .digit(digit)
    );

    // ---------------- LEDs and 7-segment display ----------------
    wire pass  = exited && exit_ok && complete && (errors == 16'd0);
    wire ended = exited || trapped;

    reg [25:0] blink;
    always @(posedge clk) begin
        if (rst) begin
            blink <= 26'd0;
            led   <= 16'd0;
        end else begin
            blink <= blink + 26'd1;
            led   <= {images[7:0], 3'b000, (errors != 16'd0), trapped, pass, exited, blink[25]};
        end
    end

    localparam [4:0] BLANK = 5'd16, L_P = 5'd17, L_S = 5'd18, L_I = 5'd19, L_L = 5'd20;
    localparam [4:0] L_A = 5'd10, L_F = 5'd15;
    wire [39:0] running  = {{7{BLANK}}, (images == 9'd0) ? BLANK : {1'b0, digit}};
    wire [39:0] finished = {pass ? {L_P, L_A, L_S, L_S} : {L_F, L_A, L_I, L_L},
                            1'b0, errors[15:12], 1'b0, errors[11:8], 1'b0, errors[7:4], 1'b0, errors[3:0]};

    seven_seg display (.clk(clk), .rst(rst), .codes(ended ? finished : running), .seg(seg), .an(an));
    assign dp = 1'b1;                 // decimal points off
endmodule
