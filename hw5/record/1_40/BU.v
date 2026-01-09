module BU(
    input  [22:0] X,
    input  [22:0] Y,
    input  [22:0] TF,
    output [22:0] A,
    output [22:0] B
);
    localparam [22:0] Q  = 23'd8380417;
    localparam [23:0] MU = 24'd8396807; // floor(2^46 / Q)

    // mul = TF * Y (<= 46 bits)
    wire [45:0] mul;
    assign mul = TF * Y;

    // q_hat = floor(mul * MU / 2^46)
    // mul(46) * MU(24) = 70 bits
    wire [69:0] mul_mu;
    assign mul_mu = mul * MU;

    wire [23:0] q_hat;
    assign q_hat = mul_mu[69:46]; // >>46

    // r = mul - q_hat*Q
    // q_hat(24) * Q(23) = 47 bits
    wire [46:0] q_mul;
    assign q_mul = q_hat * Q;

    wire [46:0] r0;
    assign r0 = {1'b0,mul} - q_mul;

    // final correction:最多減 2 次就會 < Q
    wire [22:0] r1 = (r0 >= Q) ? (r0 - Q) : r0[22:0];
    wire [22:0] zY = (r1 >= Q) ? (r1 - Q) : r1;

    // A = X + zY mod Q
    wire [23:0] add_tmp = X + zY;
    assign A = (add_tmp >= Q) ? (add_tmp - Q) : add_tmp[22:0];

    // B = X - zY mod Q
    wire signed [24:0] sub_tmp = {1'b0,X} - {1'b0,zY};
    assign B = (sub_tmp < 0) ? (sub_tmp + Q) : sub_tmp[22:0];

endmodule
