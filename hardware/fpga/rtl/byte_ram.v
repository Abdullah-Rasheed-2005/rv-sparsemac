// byte_ram.v - One byte lane of the system RAM (block RAM)
//
// The CPU can write single bytes, so the 32-bit RAM is built from four of these,
// one for every byte of the word. Read and write use the same address and the
// read data comes one clock later, which is exactly what a block RAM does.
//
// Keeping the lanes separate also keeps every memory below 1,000,000 bits.
// Vivado refuses larger variables unless a hidden setting is changed.
module byte_ram #(
    parameter WORDS = 86016,
    parameter AW    = 17,
    parameter INIT  = "hardware/fpga/mem/ram_byte0.hex"   // one byte per line, WORDS lines
) (
    input  wire          clk,
    input  wire          en,          // access in this cycle
    input  wire          we,          // 1 = write, 0 = read
    input  wire [AW-1:0] addr,
    input  wire [7:0]    din,
    output reg  [7:0]    dout
);
    (* ram_style = "block" *) reg [7:0] mem [0:WORDS-1];

    initial $readmemh(INIT, mem);

    always @(posedge clk)
        if (en) begin
            if (we) mem[addr] <= din;
            dout <= mem[addr];
        end
endmodule
