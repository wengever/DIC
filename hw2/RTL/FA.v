`include "HA.v"

module FA(
	input 	   x,
	input 	   y,
	input 	c_in,
	output     s, 
	output  c_out
);

wire w1, w2, w3;

HA u1(.x(x), .y(y), .s(w1), .c(w2));
HA u2(.x(c_in), .y(w1), .s(s), .c(w3));

or (c_out, w2, w3);

endmodule

