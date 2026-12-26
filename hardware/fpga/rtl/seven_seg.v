// seven_seg.v - Drives the eight 7-segment digits of the Nexys A7
//
// All digits share the same segment wires, so only one digit is on at a time and
// the block walks through them fast enough for the eye to see all of them.
// Segments and digit enables are active low.
//
// Every digit is a 5-bit code: 0..15 = hex digit, then the letters below.
module seven_seg #(
    parameter SLOW = 16               // one digit is on for 2^SLOW clock cycles
) (
    input  wire        clk,
    input  wire        rst,
    input  wire [39:0] codes,         // digit 7 (left) in bits 39:35 ... digit 0 in bits 4:0
    output reg  [6:0]  seg,           // {CG, CF, CE, CD, CC, CB, CA}
    output reg  [7:0]  an
);
    localparam BLANK = 5'd16, L_P = 5'd17, L_S = 5'd18, L_I = 5'd19, L_L = 5'd20;

    reg [SLOW+2:0] cnt;
    wire [2:0]     sel  = cnt[SLOW+2:SLOW];
    reg  [4:0]     code;
    reg  [6:0]     on;                // 1 = segment lit, {g,f,e,d,c,b,a}

    always @* begin
        case (sel)
            3'd0: code = codes[4:0];
            3'd1: code = codes[9:5];
            3'd2: code = codes[14:10];
            3'd3: code = codes[19:15];
            3'd4: code = codes[24:20];
            3'd5: code = codes[29:25];
            3'd6: code = codes[34:30];
            default: code = codes[39:35];
        endcase
        case (code)
            5'd0:  on = 7'h3F;
            5'd1:  on = 7'h06;
            5'd2:  on = 7'h5B;
            5'd3:  on = 7'h4F;
            5'd4:  on = 7'h66;
            5'd5:  on = 7'h6D;
            5'd6:  on = 7'h7D;
            5'd7:  on = 7'h07;
            5'd8:  on = 7'h7F;
            5'd9:  on = 7'h6F;
            5'd10: on = 7'h77;        // A
            5'd11: on = 7'h7C;        // b
            5'd12: on = 7'h39;        // C
            5'd13: on = 7'h5E;        // d
            5'd14: on = 7'h79;        // E
            5'd15: on = 7'h71;        // F
            L_P:   on = 7'h73;
            L_S:   on = 7'h6D;
            L_I:   on = 7'h06;
            L_L:   on = 7'h38;
            default: on = 7'h00;      // BLANK
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            cnt <= 0;
            seg <= 7'h7F;
            an  <= 8'hFF;
        end else begin
            cnt <= cnt + 1'b1;
            seg <= ~on;
            an  <= ~(8'd1 << sel);
        end
    end
endmodule
