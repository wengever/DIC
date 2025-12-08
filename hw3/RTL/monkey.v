`timescale 1ns/10ps
module LBP ( 
    input             clk       , 
    input             reset     , 
    output reg [13:0] RGB_addr  , 
    output reg        RGB_req   , 
    input             RGB_ready , 
    input      [23:0] RGB_data  ,
    output reg [13:0] lbp_addr  , 
    output reg        lbp_valid , 
    output reg [7:0]  lbp_data  , 
    output reg [13:0] gray_addr , 
    output reg        gray_valid, 
    output reg [7:0]  gray_data , 
    output reg        finish
);

reg [13:0] addr_cnt;
reg [13:0] base;
reg [7:0] gray_img [0:16383];
reg [7:0] LBP_value;

integer i;
reg [7:0] gc;
reg [7:0] gp [0:7];
reg [7:0] val;
reg [2:0] state, nxt_state;

wire [7:0] R = RGB_data[23:16];
wire [7:0] G = RGB_data[15:8];
wire [7:0] B = RGB_data[7:0];
wire [7:0] gray_val = (R + G + B) / 3;


parameter
IDLE       = 0,
REQ_RGB    = 1,
WRITE_GRAY = 2,
LBP_CAL    = 3,
WRITE_LBP  = 4,
DONE       = 5;

always @(posedge clk or posedge reset) begin
    if (reset) begin
        state <= IDLE;
    end 
    else begin
        state <= nxt_state;
    end
end

always @(*) begin
    case (state)
        IDLE: begin
            nxt_state = (RGB_ready == 1)? REQ_RGB : IDLE;
        end
        REQ_RGB : begin
            nxt_state = WRITE_GRAY;
        end
        WRITE_GRAY: begin
            nxt_state = (addr_cnt == 16383)? LBP_CAL : REQ_RGB;
        end
        LBP_CAL: begin
            nxt_state = WRITE_LBP;
        end
        WRITE_LBP: begin
            nxt_state = (addr_cnt == 16383)? DONE : LBP_CAL;
        end
        DONE: begin
            nxt_state = DONE;
        end
    endcase
end

always @(posedge clk or posedge reset) begin
    if(reset) begin
        addr_cnt <= 0;
        // RGB
        RGB_addr   <= 0;
        RGB_req    <= 0;
        // LBP
        lbp_addr   <= 0;
        lbp_valid  <= 0;
        lbp_data   <= 0;
        // gray
        gray_addr  <= 0;
        gray_valid <= 0;
        gray_data  <= 0;
        finish     <= 0;
    end
    else begin
        case (state) 
            IDLE : begin
                RGB_req <= (RGB_ready == 1)? 1 : 0;
            end
            REQ_RGB: begin
                RGB_req <= 1;
                RGB_addr <= addr_cnt;
            end
            WRITE_GRAY: begin
                gray_img[addr_cnt] <= gray_val;
                gray_valid <= 1;
                gray_addr <= addr_cnt;
                gray_data <= gray_val;

                if (addr_cnt < 16383)
                    addr_cnt <= addr_cnt + 1;
                else
                    addr_cnt <= 0;
            end
            LBP_CAL: begin
                gray_valid <= 0;
                lbp_addr <= addr_cnt;
            end
            WRITE_LBP: begin
                lbp_valid <= 1;
                lbp_data <= LBP_value;

                if (addr_cnt < 16383)
                    addr_cnt <= addr_cnt + 1;
                else
                    addr_cnt <= 0;
            end
            DONE: begin
                lbp_valid <= 0;
                finish <= 1;
            end
        endcase
    end
end

always @(*) begin
    case(state)
        LBP_CAL : begin
            if (addr_cnt < 128 || addr_cnt >= 16256 || addr_cnt % 128 == 0 || addr_cnt % 128 == 127)
                    LBP_value = 0;
            else begin
                base = addr_cnt;
                gc = gray_img[base];
                gp[0] = gray_img[base - 129];
                gp[1] = gray_img[base - 128];
                gp[2] = gray_img[base - 127];
                gp[3] = gray_img[base - 1];
                gp[4] = gray_img[base + 1];
                gp[5] = gray_img[base + 127];
                gp[6] = gray_img[base + 128];
                gp[7] = gray_img[base + 129];
                val = 0;
                for (i=0; i<8; i=i+1)
                    if (gp[i] >= gc) val = val + (1 << i);
                LBP_value = val;
            end
        end
    endcase
end
endmodule
