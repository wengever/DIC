`timescale 1ns/10ps
module LBP(
    input clk,
    input reset,
    output reg [13:0] RGB_addr,
    output reg        RGB_req,
    input             RGB_ready,
    input      [23:0] RGB_data,

    output reg [13:0] gray_addr,
    output reg        gray_valid,
    output reg [7:0]  gray_data,

    output reg [13:0] lbp_addr,
    output reg        lbp_valid,
    output reg [7:0]  lbp_data,

    output reg        finish
);

// ===================================================
// Internal grayscale memory (must match testbench timing)
// ===================================================
reg [7:0] gray_mem [0:16383];

// neighbor gp + center gc
reg [7:0] gp[0:7];
reg [7:0] gc;
integer base;

// ===================================================
// FSM States
// ===================================================
localparam S_IDLE       = 0,
           S_REQ_RGB    = 1,
           S_GET_RGB    = 2,
           S_WRITE_GRAY = 3,
           S_LBP        = 4,
           S_DONE       = 5;

reg [2:0] state, next_state;

// ===================================================
reg [13:0] cnt_gray;
reg [13:0] cnt_lbp;
reg [7:0]  gray_temp;

// ===================================================
// FSM transition
// ===================================================
always @(posedge clk or posedge reset) begin
    if (reset) state <= S_IDLE;
    else       state <= next_state;
end

always @(*) begin
    case (state)
        S_IDLE:        next_state = RGB_ready ? S_REQ_RGB : S_IDLE;
        S_REQ_RGB:     next_state = S_GET_RGB;
        S_GET_RGB:     next_state = S_WRITE_GRAY;
        S_WRITE_GRAY:  next_state = (cnt_gray == 16383) ? S_LBP : S_REQ_RGB;
        S_LBP:         next_state = (cnt_lbp == 16383) ? S_DONE : S_LBP;
        S_DONE:        next_state = S_DONE;
        default:       next_state = S_IDLE;
    endcase
end

// ===================================================
// Sequential logic
// ===================================================
always @(posedge clk or posedge reset) begin
    if (reset) begin
        RGB_req    <= 0;
        gray_valid <= 0;
        lbp_valid  <= 0;
        finish     <= 0;
        cnt_gray   <= 0;
        cnt_lbp    <= 0;
    end else begin

        case (state)

        // ------------------------
        S_IDLE: begin
            RGB_req    <= 0;
            gray_valid <= 0;
            lbp_valid  <= 0;
            finish     <= 0;
            cnt_gray   <= 0;
            cnt_lbp    <= 0;
        end

        // ------------------------
        S_REQ_RGB: begin
            gray_valid <= 0;  // important: clear ONLY here
            RGB_req    <= 1;
            RGB_addr   <= cnt_gray;
        end

        // ------------------------
        S_GET_RGB: begin
            RGB_req <= 0;
            gray_temp <= (RGB_data[23:16] +
                          RGB_data[15:8] +
                          RGB_data[7:0]) / 3;
        end

        // ------------------------
        // Gray output (must hold one full cycle!)
        // ------------------------
        S_WRITE_GRAY: begin
            gray_valid <= 1;              // hold from posedge → negedge
            gray_addr  <= cnt_gray;
            gray_data  <= gray_temp;

            cnt_gray <= cnt_gray + 1;
        end

        // ------------------------
        // LBP PHASE
        // ------------------------
        S_LBP: begin
            gray_valid <= 0;
            lbp_valid  <= 1;
            lbp_addr   <= cnt_lbp;

            if (cnt_lbp < 128 || cnt_lbp >= 16256 ||
                cnt_lbp % 128 == 0 || cnt_lbp % 128 == 127)
            begin
                lbp_data <= 0;
            end
            else begin
                base = cnt_lbp;

                gc = gray_mem[base];

                gp[0] = gray_mem[base - 129];
                gp[1] = gray_mem[base - 128];
                gp[2] = gray_mem[base - 127];
                gp[3] = gray_mem[base - 1];
                gp[4] = gray_mem[base + 1];
                gp[5] = gray_mem[base + 127];
                gp[6] = gray_mem[base + 128];
                gp[7] = gray_mem[base + 129];

                lbp_data <=
                    ((gp[0] >= gc) << 0) |
                    ((gp[1] >= gc) << 1) |
                    ((gp[2] >= gc) << 2) |
                    ((gp[3] >= gc) << 3) |
                    ((gp[4] >= gc) << 4) |
                    ((gp[5] >= gc) << 5) |
                    ((gp[6] >= gc) << 6) |
                    ((gp[7] >= gc) << 7);
            end

            cnt_lbp <= cnt_lbp + 1;
        end

        // ------------------------
        S_DONE: begin
            lbp_valid <= 0;
            finish <= 1;
        end

        endcase
    end
end

// ===================================================
// Internal gray_mem write @ negedge (same as testbench)
// ===================================================
always @(negedge clk) begin
    if (gray_valid)
        gray_mem[gray_addr] <= gray_data;
end

endmodule
