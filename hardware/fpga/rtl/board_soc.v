// board_soc.v - PicoRV32 + sparse accelerator + block RAM, ready for an FPGA
//
//        +-----------+   memory bus   +------------------------------+
//        | PicoRV32  | <------------> | RAM 336 KB (4 x byte_ram)    |
//        |           |                | console -> uart_tx           |
//        |           |  PCPI wires    | result  -> result_check      |
//        |           | <--------+     | exit    -> status outputs    |
//        +-----------+          |     +------------------------------+
//                               v              ^
//                        sparsemac_pcpi -------+  (image loader, second bus master)
//
// This is the system of hardware/tb/tb_soc.v with real hardware in the place of
// the testbench "devices". The memory map (firmware/layout.h), the firmware and
// the bus timing are the same: every access takes two clock cycles and the CPU
// has priority over the loader. So the cycle counts that the firmware measures
// on the board must be equal to the ones of `make sim-soc-budget`.
//
// The only difference in timing: a write to the console waits until the serial
// port is free. The firmware never prints inside a measured part.
//
// The RAM is smaller than in the testbench (336 instead of 512 KB). The firmware
// data ends at 0x53240, so nothing is lost, and it fits the XC7A100T.
`include "layout.vh"          // made from firmware/layout.h by the build scripts
`ifndef MEMDIR
  `define MEMDIR "hardware/fpga/mem"
`endif
// The number in mem/hidden_shift.hex, set by the build scripts. With -1 the accelerator
// reads the file itself, which works in a simulator but not in Vivado.
`ifndef HIDDEN_SHIFT
  `define HIDDEN_SHIFT -1
`endif
module board_soc #(
    parameter CLKS_PER_BIT = 434
) (
    input  wire        clk,
    input  wire        rst,

    output wire        uart_txd,

    output reg         exited,        // the firmware has finished
    output reg         exit_ok,       // ... with exit code 0
    output reg         trapped,       // the CPU stopped at an illegal instruction or address
    output wire [15:0] errors,        // results that differ from the golden values
    output wire        complete,      // all 5500 results have arrived
    output wire [8:0]  images,        // images finished so far
    output wire [3:0]  digit          // last predicted digit
);
    localparam WORDS = 86016;         // 336 KB = 0x54000 bytes
    wire resetn = !rst;

    // ---------------- CPU ----------------
    wire        trap;
    wire        mem_valid, mem_instr;
    reg         mem_ready;
    wire [31:0] mem_addr, mem_wdata, mem_rdata;
    wire [3:0]  mem_wstrb;

    wire        pcpi_valid, pcpi_wr, pcpi_wait, pcpi_ready;
    wire [31:0] pcpi_insn, pcpi_rs1, pcpi_rs2, pcpi_rd;

    // second bus master: the image loader of the accelerator (SMAC.RUNM)
    wire        ld_valid;
    wire [31:0] ld_addr, ld_rdata;
    reg         ld_ready;

    // same configuration as in hardware/tb/tb_soc.v
    picorv32 #(
        .ENABLE_COUNTERS     (1),
        .ENABLE_COUNTERS64   (1),
        .ENABLE_REGS_16_31   (1),
        .ENABLE_REGS_DUALPORT(1),
        .CATCH_MISALIGN      (1),
        .CATCH_ILLINSN       (1),
        .ENABLE_PCPI         (1),
        .ENABLE_MUL          (0),
        .ENABLE_FAST_MUL     (1),
        .ENABLE_DIV          (0),
        .ENABLE_IRQ          (0),
        .COMPRESSED_ISA      (0),
        .PROGADDR_RESET      (32'h0000_0000),
        .STACKADDR           (`STACK_TOP)
    ) cpu (
        .clk(clk), .resetn(resetn), .trap(trap),
        .mem_valid(mem_valid), .mem_instr(mem_instr), .mem_ready(mem_ready),
        .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_wstrb(mem_wstrb),
        .mem_rdata(mem_rdata),
        .pcpi_valid(pcpi_valid), .pcpi_insn(pcpi_insn),
        .pcpi_rs1(pcpi_rs1), .pcpi_rs2(pcpi_rs2),
        .pcpi_wr(pcpi_wr), .pcpi_rd(pcpi_rd),
        .pcpi_wait(pcpi_wait), .pcpi_ready(pcpi_ready),
        .irq(32'b0)
    );

    sparsemac_pcpi #(.ZERO_SKIP(1), .DIR(`MEMDIR), .HIDDEN_SHIFT(`HIDDEN_SHIFT)) accel (
        .clk(clk), .resetn(resetn),
        .pcpi_valid(pcpi_valid), .pcpi_insn(pcpi_insn),
        .pcpi_rs1(pcpi_rs1), .pcpi_rs2(pcpi_rs2),
        .pcpi_wr(pcpi_wr), .pcpi_rd(pcpi_rd),
        .pcpi_wait(pcpi_wait), .pcpi_ready(pcpi_ready),
        .ld_valid(ld_valid), .ld_addr(ld_addr), .ld_rdata(ld_rdata), .ld_ready(ld_ready)
    );

    // ---------------- who gets the bus in this cycle ----------------
    wire wr         = |mem_wstrb;
    wire is_console = wr && (mem_addr == `MMIO_CONSOLE);
    wire is_result  = wr && (mem_addr == `MMIO_RESULT);
    wire is_exit    = wr && (mem_addr == `MMIO_EXIT);
    wire uart_ready;

    wire cpu_go = mem_valid && !mem_ready && !(is_console && !uart_ready);
    wire ld_go  = !mem_valid && ld_valid && !ld_ready;      // only when the CPU does not want the bus

    always @(posedge clk) begin
        if (rst) begin
            mem_ready <= 1'b0;
            ld_ready  <= 1'b0;
        end else begin
            mem_ready <= cpu_go;
            ld_ready  <= ld_go;
        end
    end

    // ---------------- RAM ----------------
    wire [31:0] bus_addr = mem_valid ? mem_addr : ld_addr;
    wire        in_ram   = (bus_addr[31:2] < WORDS);
    wire        ram_en   = (cpu_go || ld_go) && in_ram;
    wire [31:0] ram_q;
    reg         ram_hit;              // the last access was inside the RAM

    always @(posedge clk) if (cpu_go || ld_go) ram_hit <= in_ram;

    byte_ram #(.WORDS(WORDS), .INIT({`MEMDIR, "/ram_byte0.hex"})) ram0 (
        .clk(clk), .en(ram_en), .we(cpu_go && mem_wstrb[0]), .addr(bus_addr[18:2]), .din(mem_wdata[7:0]),   .dout(ram_q[7:0]));
    byte_ram #(.WORDS(WORDS), .INIT({`MEMDIR, "/ram_byte1.hex"})) ram1 (
        .clk(clk), .en(ram_en), .we(cpu_go && mem_wstrb[1]), .addr(bus_addr[18:2]), .din(mem_wdata[15:8]),  .dout(ram_q[15:8]));
    byte_ram #(.WORDS(WORDS), .INIT({`MEMDIR, "/ram_byte2.hex"})) ram2 (
        .clk(clk), .en(ram_en), .we(cpu_go && mem_wstrb[2]), .addr(bus_addr[18:2]), .din(mem_wdata[23:16]), .dout(ram_q[23:16]));
    byte_ram #(.WORDS(WORDS), .INIT({`MEMDIR, "/ram_byte3.hex"})) ram3 (
        .clk(clk), .en(ram_en), .we(cpu_go && mem_wstrb[3]), .addr(bus_addr[18:2]), .din(mem_wdata[31:24]), .dout(ram_q[31:24]));

    assign mem_rdata = ram_hit ? ram_q : 32'd0;
    assign ld_rdata  = mem_rdata;

    // ---------------- devices ----------------
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) console (
        .clk(clk), .rst(rst),
        .valid(cpu_go && is_console), .data(mem_wdata[7:0]),
        .ready(uart_ready), .tx(uart_txd)
    );

    result_check #(.EXPECTED({`MEMDIR, "/expected.hex"})) check (
        .clk(clk), .rst(rst),
        .valid(cpu_go && is_result), .data(mem_wdata),
        .errors(errors), .images(images), .digit(digit), .complete(complete)
    );

    always @(posedge clk) begin
        if (rst) begin
            exited  <= 1'b0;
            exit_ok <= 1'b0;
            trapped <= 1'b0;
        end else begin
            if (cpu_go && is_exit) begin
                exited  <= 1'b1;
                exit_ok <= (mem_wdata == 32'd0);
            end
            if (trap) trapped <= 1'b1;
        end
    end
endmodule
