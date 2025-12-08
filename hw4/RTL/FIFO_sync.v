module FIFO_sync(
    input             clk     ,
    input             rst     ,
    input             wr_en   ,
    input             rd_en   ,
    input       [7:0] data_in ,
    output            full    ,
    output            empty   ,
    output      [7:0] data_out
);

// ---------------------------------------------------------------------
// Parameters
// ---------------------------------------------------------------------
localparam DEPTH = 32;
localparam PTR_W = 5;   // log2(32)

// ---------------------------------------------------------------------
// Internal Registers
// ---------------------------------------------------------------------
reg  [7:0] mem [0:DEPTH-1];
reg  [PTR_W-1:0] wr_ptr, rd_ptr;
reg  [PTR_W:0]   cnt;           // 0 ~ 32, 用於 full/empty 判斷
reg  [7:0]       data_out_r;

// ---------------------------------------------------------------------
// Output
// ---------------------------------------------------------------------
assign data_out = data_out_r;
assign full  = (cnt == DEPTH);
assign empty = (cnt == 0);

// ---------------------------------------------------------------------
// Main FIFO Logic
// ---------------------------------------------------------------------
always @(posedge clk or posedge rst) begin
    if (rst) begin
        wr_ptr     <= 0;
        rd_ptr     <= 0;
        cnt        <= 0;
        data_out_r <= 0;
    end else begin

        // ----------------------------
        // WRITE (if not full)
        // ----------------------------
        if (wr_en && !full) begin
            mem[wr_ptr] <= data_in;
            wr_ptr <= wr_ptr + 1'b1;
        end

        if (rd_en) begin
            if (!empty) begin
                data_out_r <= mem[rd_ptr];
                rd_ptr <= rd_ptr + 1'b1;
            end else begin
                // 在 underflow 時 data_out 必須清為 0 
                data_out_r <= 8'd0;
            end
        end

        // ----------------------------
        // Count update
        // (同 cycle 同時讀寫 → cnt 不變)
        // ----------------------------
        case ({wr_en && !full, rd_en && !empty})
            2'b10: cnt <= cnt + 1;   // write only
            2'b01: cnt <= cnt - 1;   // read only
            default: cnt <= cnt;     // both or none
        endcase

    end
end

endmodule
