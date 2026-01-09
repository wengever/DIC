module Mul_Mod (
    input  wire        clk,
    input  wire        rst,
    input  wire [22:0] A,
    input  wire [22:0] B,
    output reg  [23:0] Z
);
    localparam [23:0] MOD_Q = 24'd8380417;

    // -------------------------
    // Stage 0 : partial product
    // -------------------------
    wire [28:0] a_mul_b_high = A * B[22:17];
    wire [39:0] a_mul_b_low  = A * B[16:0];
    wire [45:0] mult_full   = ({a_mul_b_high, 17'b0}) + ({6'b0, a_mul_b_low});

    reg [45:0] mult_reg;

    // -------------------------
    // Stage 1 : reduction
    // -------------------------
    wire [23:0] red_v0 = mult_reg[45:22];
    wire [23:0] red_v1 = (red_v0 >> 10);
    wire [9:0]  red_v2 = red_v0[9:0];

    wire [24:0] red_sum     = {1'b0, red_v0} + {1'b0, red_v1};
    wire [34:0] red_concat = {red_sum, red_v2};

    wire [24:0] red_shift1 = {red_v0, 1'b0};
    wire [25:0] red_acc1   = {2'b0, red_v0} + {1'b0, red_shift1};

    wire [23:0] red_shift2 = (red_v0 >> 1);
    wire [25:0] red_acc2   = red_acc1 + {2'b0, red_shift2};

    wire [15:0] red_trim   = {2'b00, red_acc2[25:12]};
    wire [34:0] red_total  = red_concat + {{19{1'b0}}, red_trim};

    wire [23:0] w_val      = red_total[34:11];
    wire        w_lsb      = w_val[0];
    wire [10:0] w_high     = w_val[23:13];
    wire [10:0] w_low      = w_val[10:0];

    wire [10:0] w_diff     = w_high - w_low;
    wire        x_sign     = w_lsb ^ w_diff[10];
    wire [9:0]  x_low      = w_diff[9:0];
    wire [12:0] x_tail     = w_val[12:0];

    wire [23:0] red_x      = {x_sign, x_low, x_tail};
    wire [23:0] red_y      = mult_reg[23:0];
    wire [23:0] sub1       = red_y - red_x;
    wire [23:0] sub2       = sub1 - MOD_Q;
    wire [23:0] result_w  = sub2[23] ? sub1 : sub2;

    // -------------------------
    // Registers
    // -------------------------
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            mult_reg <= 46'd0;
            Z        <= 24'd0;
        end else begin
            mult_reg <= mult_full;
            Z        <= result_w;
        end
    end
endmodule
module BU (
    input  wire        clk,
    input  wire        rst,
    input  wire [22:0] a,
    input  wire [22:0] b,
    input  wire [22:0] w,
    output wire [22:0] y0,
    output wire [22:0] y1
);
    localparam [23:0] MOD = 24'd8380417;

    // -------------------------
    // modular multiplication
    // -------------------------
    wire [23:0] mul_out;
    Mul_Mod u_mul (
        .clk(clk),
        .rst(rst),
        .A(b),
        .B(w),
        .Z(mul_out)
    );

    // align a (2 cycles)
    reg [22:0] a_pipe1, a_pipe2;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            a_pipe1 <= 0;
            a_pipe2 <= 0;
        end else begin
            a_pipe1 <= a;
            a_pipe2 <= a_pipe1;
        end
    end

    wire [22:0] t_val = mul_out[22:0];

    wire [23:0] sum_raw = {1'b0, a_pipe2} + {1'b0, t_val};
    wire [23:0] sub_raw = {1'b0, a_pipe2} + MOD - {1'b0, t_val};

    assign y0 = (sum_raw >= MOD) ? sum_raw - MOD : sum_raw;
    assign y1 = (sub_raw >= MOD) ? sub_raw - MOD : sub_raw;
endmodule
