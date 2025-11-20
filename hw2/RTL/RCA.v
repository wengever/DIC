`include "FA.v"

module RCA(
	input  [3:0]   x,
	input  [3:0]   y,
	input 		c_in,
	output [3:0]   s,
	output     c_out
);

wire c1, c2, c3;

FA u1(x[0], y[0], c_in, s[0], c1);
FA u2(x[1], y[1], c1, s[1], c2);
FA u3(x[2], y[2], c2, s[2], c3);
FA u4(x[3], y[3], c3, s[3], c_out);

endmodule

