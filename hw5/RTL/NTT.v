module NTT(
    input         clk,
    input         rst,
    output        input_ready,
    input         input_valid,
    input  [22:0] input_data,
    output  [7:0] tf_addr,
    input  [22:0] tf_data,
    output        output_valid,
    output [22:0] output_data
);

    // =========================================================
    // Dual-port buffer memory (sync read)
    // =========================================================
    reg [22:0] buf_mem [0:255];

    reg [7:0]  buf_addr0, buf_addr1;
    reg [22:0] buf_din0,  buf_din1;
    reg        buf_wr0,   buf_wr1;
    reg [22:0] buf_dout0, buf_dout1;

    always @(posedge clk) begin
        if (buf_wr0)
            buf_mem[buf_addr0] <= buf_din0;
        buf_dout0 <= buf_mem[buf_addr0];
    end

    always @(posedge clk) begin
        if (buf_wr1)
            buf_mem[buf_addr1] <= buf_din1;
        buf_dout1 <= buf_mem[buf_addr1];
    end

    // =========================================================
    // FSM state encoding
    // =========================================================
    localparam ST_LOAD  = 3'd0,
               ST_ADDR  = 3'd1,
               ST_WAIT  = 3'd2,
               ST_EXEC  = 3'd3,
               ST_DUMP  = 3'd4;

    reg [2:0] state_q;

    // =========================================================
    // Control counters
    // =========================================================
    reg [8:0] in_idx;
    reg [9:0] iter_cnt;

    reg [8:0] out_rd_idx;
    reg [8:0] out_sent_cnt;
    reg       out_prefetch;

    reg       rd_latency_ok;

    // =========================================================
    // Interface registers
    // =========================================================
    reg        input_ready_q;
    reg [7:0]  tw_addr_q;
    reg [22:0] out_data_q;
    reg        out_valid_q;

    assign input_ready  = input_ready_q;
    assign tf_addr      = tw_addr_q;
    assign output_data  = out_data_q;
    assign output_valid = out_valid_q;

    // =========================================================
    // NTT index generation 
    // =========================================================
    wire [2:0] stage_id   = iter_cnt[9:7];
    wire [6:0] stage_pos  = iter_cnt[6:0];

    wire [7:0] span_len   = 8'd1 << (7 - stage_id);
    wire [7:0] grp_base   = (stage_pos >> (7 - stage_id)) << (8 - stage_id);
    wire [7:0] elem_off   = stage_pos & (span_len - 1'b1);

    wire [7:0] rd_addr_l  = grp_base + elem_off;
    wire [7:0] rd_addr_h  = rd_addr_l + span_len;
    wire [7:0] tw_sel     = (8'd1 << stage_id) + (stage_pos >> (7 - stage_id));

    // =========================================================
    // Butterfly Unit
    // =========================================================
    wire [22:0] bf_y0, bf_y1;

    BU u_bu (
        .clk (clk),
        .rst (rst),
        .a   (buf_dout0),
        .b   (buf_dout1),
        .w   (tf_data),
        .y0  (bf_y0),
        .y1  (bf_y1)
    );

    // =========================================================
    // FSM sequential logic
    // =========================================================
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state_q        <= ST_LOAD;
            in_idx         <= 0;
            iter_cnt       <= 0;

            out_rd_idx     <= 0;
            out_sent_cnt   <= 0;
            out_prefetch   <= 0;

            rd_latency_ok  <= 0;

            input_ready_q  <= 1;
            tw_addr_q      <= 0;

            out_valid_q    <= 0;
            out_data_q     <= 0;
        end else begin
            out_valid_q <= 0;

            case (state_q)

                // ---------------------------------
                // LOAD input samples
                // ---------------------------------
                ST_LOAD: begin
                    input_ready_q <= 1;
                    if (input_valid && input_ready_q) begin
                        if (in_idx == 9'd255) begin
                            in_idx        <= 0;
                            input_ready_q <= 0;
                            iter_cnt      <= 0;
                            state_q       <= ST_ADDR;
                        end else begin
                            in_idx <= in_idx + 1;
                        end
                    end
                end

                // ---------------------------------
                // Address / twiddle setup
                // ---------------------------------
                ST_ADDR: begin
                    tw_addr_q     <= tw_sel;
                    rd_latency_ok <= 0;
                    state_q      <= ST_WAIT;
                end

                // ---------------------------------
                // Sync-read latency absorb
                // ---------------------------------
                ST_WAIT: begin
                    rd_latency_ok <= 1;
                    if (rd_latency_ok)
                        state_q <= ST_EXEC;
                end

                // ---------------------------------
                // Execute butterfly + writeback
                // ---------------------------------
                ST_EXEC: begin
                    if (iter_cnt == 10'd1023) begin
                        out_rd_idx   <= 0;
                        out_sent_cnt <= 0;
                        out_prefetch <= 0;
                        state_q      <= ST_DUMP;
                    end else begin
                        iter_cnt <= iter_cnt + 1;
                        state_q  <= ST_ADDR;
                    end
                end

                // ---------------------------------
                // Output transformed data
                // ---------------------------------
                ST_DUMP: begin
                    if (!out_prefetch) begin
                        out_prefetch <= 1;
                        out_rd_idx   <= 9'd1;
                        out_sent_cnt <= 0;
                    end else begin
                        out_valid_q <= 1;
                        out_data_q  <= buf_dout0;

                        if (out_sent_cnt == 9'd255) begin
                            input_ready_q <= 1;
                            out_prefetch  <= 0;
                            state_q       <= ST_LOAD;
                        end else begin
                            out_sent_cnt <= out_sent_cnt + 1;
                            if (out_rd_idx < 9'd255)
                                out_rd_idx <= out_rd_idx + 1;
                        end
                    end
                end

            endcase
        end
    end

    // =========================================================
    // Buffer control logic (combinational)
    // =========================================================
    always @* begin
        buf_wr0   = 0;
        buf_wr1   = 0;
        buf_addr0 = 0;
        buf_addr1 = 0;
        buf_din0  = 0;
        buf_din1  = 0;

        case (state_q)

            ST_LOAD: begin
                if (input_valid && input_ready_q) begin
                    buf_wr0   = 1;
                    buf_addr0 = in_idx[7:0];
                    buf_din0  = input_data;
                end
            end

            ST_ADDR,
            ST_WAIT: begin
                buf_addr0 = rd_addr_l;
                buf_addr1 = rd_addr_h;
            end

            ST_EXEC: begin
                buf_addr0 = rd_addr_l;
                buf_addr1 = rd_addr_h;
                buf_wr0   = 1;
                buf_wr1   = 1;
                buf_din0  = bf_y0;
                buf_din1  = bf_y1;
            end

            ST_DUMP: begin
                buf_addr0 = out_rd_idx[7:0];
            end

        endcase
    end

endmodule
