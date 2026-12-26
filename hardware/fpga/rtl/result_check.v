// result_check.v - Compares every result of the CPU with the golden value
//
// In simulation the testbench compares the logits. On the board there is no
// testbench, so this small block does the same job in hardware. The firmware
// writes 11 words per image (10 logits, then the predicted digit), for 100
// images in 5 passes:
//     pass 0       no budget            compared with golden set 0
//     pass 1 to 4  budget of 1000       compared with golden set 1
// The golden values are in one ROM: set 0 first, set 1 behind it.
module result_check #(
    parameter EXPECTED = "hardware/fpga/mem/expected.hex",   // 2 x 1100 words
    parameter SET      = 1100,        // words per pass: 100 images x 11
    parameter TOTAL    = 5500         // words of the complete run: 5 passes
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        valid,         // one result word is written in this cycle
    input  wire [31:0] data,
    output reg  [15:0] errors,        // words that differ from the golden value
    output reg  [8:0]  images,        // images finished so far, all passes together
    output reg  [3:0]  digit,         // last predicted digit
    output wire        complete       // all words of the run have arrived
);
    (* rom_style = "block" *) reg [31:0] rom [0:2*SET-1];
    initial $readmemh(EXPECTED, rom);

    reg [11:0] addr;                  // golden word that belongs to the next result
    reg [31:0] expect_q;
    reg [12:0] count;
    reg [3:0]  col;                   // 0..9 = logit, 10 = predicted digit

    assign complete = (count == TOTAL);

    // Two results are always several cycles apart (the CPU needs a few
    // instructions for each), so the ROM output is settled when 'valid' comes.
    always @(posedge clk) expect_q <= rom[addr];

    always @(posedge clk) begin
        if (rst) begin
            addr   <= 12'd0;
            count  <= 13'd0;
            col    <= 4'd0;
            errors <= 16'd0;
            images <= 9'd0;
            digit  <= 4'd0;
        end else if (valid && !complete) begin
            count <= count + 13'd1;
            // after the last word of set 1 start set 1 again (passes 2, 3 and 4)
            addr  <= (addr == 2*SET - 1) ? SET : addr + 12'd1;
            if (data != expect_q && errors != 16'hFFFF) errors <= errors + 16'd1;
            if (col == 4'd10) begin
                col    <= 4'd0;
                images <= images + 9'd1;
                digit  <= data[3:0];
            end else begin
                col <= col + 4'd1;
            end
        end
    end
endmodule
