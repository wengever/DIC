// =====================================================
// Pipelined Modular Multiplication
// Latency: 2 cycles
// =====================================================
module Mul_Mod (
    input  wire        clk,
    input  wire        rst,
    input  wire [22:0] A,
    input  wire [22:0] B,
    output reg  [23:0] Z
);
    localparam [23:0] Q = 24'd8380417;

    // -------------------------
    // Stage 0 : partial product
    // -------------------------
    wire [28:0] aa_w = A * B[22:17];
    wire [39:0] bb_w = A * B[16:0];
    wire [45:0] U_w  = ({aa_w, 17'b0}) + ({6'b0, bb_w});

    reg [45:0] U_r;

    // -------------------------
    // Stage 1 : reduction
    // -------------------------
    wire [23:0] V0 = U_r[45:22];
    wire [23:0] V1 = (V0 >> 10);
    wire [9:0]  V2 = V0[9:0];

    wire [24:0] V_sum    = {1'b0, V0} + {1'b0, V1};
    wire [34:0] V_concat = {V_sum, V2};

    wire [24:0] V3 = {V0, 1'b0};
    wire [25:0] V4 = {2'b0, V0} + {1'b0, V3};

    wire [23:0] V5 = (V0 >> 1);
    wire [25:0] V6 = V4 + {2'b0, V5};

    wire [15:0] V7 = {2'b00, V6[25:12]};
    wire [34:0] VV = V_concat + {{19{1'b0}}, V7};

    wire [23:0] W  = VV[34:11];
    wire        W1 = W[0];
    wire [10:0] W2 = W[23:13];
    wire [10:0] W3 = W[10:0];

    wire [10:0] W4 = W2 - W3;
    wire        X1 = W1 ^ W4[10];
    wire [9:0]  X2 = W4[9:0];
    wire [12:0] X3 = W[12:0];

    wire [23:0] X     = {X1, X2, X3};
    wire [23:0] Y     = U_r[23:0];
    wire [23:0] diff1 = Y - X;
    wire [23:0] diff2 = diff1 - Q;
    wire [23:0] Z_w   = diff2[23] ? diff1 : diff2;

    // -------------------------
    // Registers
    // -------------------------
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            U_r <= 46'd0;
            Z   <= 24'd0;
        end else begin
            U_r <= U_w;
            Z   <= Z_w;
        end
    end
endmodule

// =====================================================
// Butterfly Unit
// Latency: 2 cycles (aligned with Mul_Mod)
// =====================================================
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
    wire [23:0] t_mul;
    Mul_Mod u_mul (
        .clk(clk),
        .rst(rst),
        .A(b),
        .B(w),
        .Z(t_mul)
    );

    // -------------------------
    // align a (2 cycles)
    // -------------------------
    reg [22:0] a_d1, a_d2;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            a_d1 <= 23'd0;
            a_d2 <= 23'd0;
        end else begin
            a_d1 <= a;
            a_d2 <= a_d1;
        end
    end

    wire [22:0] t = t_mul[22:0];

    // -------------------------
    // butterfly (short comb path)
    // -------------------------
    wire [23:0] sum_raw = {1'b0, a_d2} + {1'b0, t};
    wire [23:0] sum_mod = (sum_raw >= MOD) ? (sum_raw - MOD) : sum_raw;

    wire [23:0] sub_raw = {1'b0, a_d2} + MOD - {1'b0, t};
    wire [23:0] sub_mod = (sub_raw >= MOD) ? (sub_raw - MOD) : sub_raw;

    assign y0 = sum_mod[22:0];
    assign y1 = sub_mod[22:0];

endmodule
