`timescale 1ns/10ps

module FourBankFIFO(
    input             clk,
    input             rst,

    // Master 0
    input             wr_en_M0,
    input      [7:0]  data_in_M0,
    input             rd_en_M0,
    input      [1:0]  rd_id_M0,
    output     [7:0]  data_out_M0,
    output            valid_M0,

    // Master 1
    input             wr_en_M1,
    input      [7:0]  data_in_M1,
    input             rd_en_M1,
    input      [1:0]  rd_id_M1,
    output     [7:0]  data_out_M1,
    output            valid_M1
);

    // ==========================================================
    //  4 個 FIFO bank
    // ==========================================================
    wire [7:0] fifo_dout [3:0];
    wire [3:0] fifo_full;
    wire [3:0] fifo_empty;

    reg  [3:0] fifo_wr_en;
    reg  [3:0] fifo_rd_en;
    reg  [7:0] fifo_din;

    genvar gi;
    generate
        for (gi = 0; gi < 4; gi = gi + 1) begin : GEN_BANK
            FIFO_sync u_fifo (
                .clk     (clk),
                .rst     (rst),
                .wr_en   (fifo_wr_en[gi]),
                .rd_en   (fifo_rd_en[gi]),
                .data_in (fifo_din),
                .full    (fifo_full[gi]),
                .empty   (fifo_empty[gi]),
                .data_out(fifo_dout[gi])
            );
        end
    endgenerate

    // ==========================================================
    //  把 master 的 request 分成「讀」或「寫」（同一 cycle 只允許一種）
    // ==========================================================
    wire m0_wr_req = wr_en_M0;
    wire m0_rd_req = rd_en_M0 & ~wr_en_M0;

    wire m1_wr_req = wr_en_M1;
    wire m1_rd_req = rd_en_M1 & ~wr_en_M1;

    wire m0_req_any = m0_wr_req | m0_rd_req;
    wire m1_req_any = m1_wr_req | m1_rd_req;

    // ==========================================================
    //  Round-Robin 仲裁（跟正解行為相同，寫法不同）
    // ==========================================================
    reg  last_served;   // 0: 上一次選 M0, 1: 上一次選 M1
    reg  grant_m0, grant_m1;

    always @(*) begin
        grant_m0 = 1'b0;
        grant_m1 = 1'b0;

        if (m0_req_any && m1_req_any) begin
            // 兩個都有 request → 看上次給誰，這次換另一個
            if (last_served == 1'b0)
                grant_m1 = 1'b1;
            else
                grant_m0 = 1'b1;
        end else if (m0_req_any) begin
            grant_m0 = 1'b1;
        end else if (m1_req_any) begin
            grant_m1 = 1'b1;
        end
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            // 正解是 reset 後第一次同時來時先讓 M0，所以這裡設成 1
            last_served <= 1'b1;
        end else begin
            if (grant_m0)
                last_served <= 1'b0;
            else if (grant_m1)
                last_served <= 1'b1;
        end
    end

    // ==========================================================
    //  LRU：用 age[0..3] 表示「多久沒被寫」（0=最新，3=最舊）
    // ==========================================================
    reg [1:0] age [3:0];      // 4 個 bank 的 age
    reg [1:0] lru_idx;        // 被選出來的 LRU bank index
    reg [1:0] max_age;
    integer   ii;

    // 選出 age 最大的那一個當 LRU
    always @(*) begin
        max_age = age[0];
        lru_idx = 2'd0;
        for (ii = 1; ii < 4; ii = ii + 1) begin
            if (age[ii] > max_age) begin
                max_age = age[ii];
                lru_idx = ii[1:0];
            end
        end
    end

    wire lru_is_full = fifo_full[lru_idx];

    // 哪個 master 寫成功 + 是否真的有寫
    wire m0_do_write = grant_m0 & m0_wr_req & ~lru_is_full;
    wire m1_do_write = grant_m1 & m1_wr_req & ~lru_is_full;
    wire any_write   = m0_do_write | m1_do_write;

    // age 更新：只有成功寫入時才更新（和正解語意相同）
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            // 初始化順序：age[0]=3, age[1]=2, age[2]=1, age[3]=0
            age[0] <= 2'd3;
            age[1] <= 2'd2;
            age[2] <= 2'd1;
            age[3] <= 2'd0;
        end else if (any_write) begin
            for (ii = 0; ii < 4; ii = ii + 1) begin
                if (ii[1:0] == lru_idx) begin
                    age[ii] <= 2'd0;                               // 被寫到 → 最新
                end else if (age[ii] != 2'd3) begin
                    age[ii] <= age[ii] + 2'd1;                     // 其餘 age+1，最多 3
                end else begin
                    age[ii] <= age[ii];
                end
            end
        end
    end

    // ==========================================================
    //  寫入控制：選 LRU bank + 選資料來源
    // ==========================================================
    always @(*) begin
        fifo_wr_en = 4'b0000;
        fifo_din   = 8'd0;

        if (any_write) begin
            // 資料來源
            fifo_din = m0_do_write ? data_in_M0 : data_in_M1;

            // 選 bank
            fifo_wr_en[lru_idx] = 1'b1;
        end
    end

    // ==========================================================
    //  讀取控制：先看指定 bank 是否 empty，再決定是否接受 read
    // ==========================================================
    wire m0_target_empty = fifo_empty[rd_id_M0];
    wire m1_target_empty = fifo_empty[rd_id_M1];

    wire m0_do_read = grant_m0 & m0_rd_req & ~m0_target_empty;
    wire m1_do_read = grant_m1 & m1_rd_req & ~m1_target_empty;

    // 對各 bank 的 rd_en：一個 cycle 最多讀一個 bank
    always @(*) begin
        fifo_rd_en = 4'b0000;

        if (m0_do_read) begin
            fifo_rd_en[rd_id_M0] = 1'b1;
        end else if (m1_do_read) begin
            fifo_rd_en[rd_id_M1] = 1'b1;
        end
    end

    // ==========================================================
    //  Read response pipeline (對齊 FIFO_sync 的 1-cycle latency)
    // ==========================================================
    reg        resp_valid;
    reg        resp_from_m1;  // 0: M0, 1: M1
    reg  [1:0] resp_bank;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            resp_valid   <= 1'b0;
            resp_from_m1 <= 1'b0;
            resp_bank    <= 2'd0;
        end else begin
            if (m0_do_read) begin
                resp_valid   <= 1'b1;
                resp_from_m1 <= 1'b0;
                resp_bank    <= rd_id_M0;
            end else if (m1_do_read) begin
                resp_valid   <= 1'b1;
                resp_from_m1 <= 1'b1;
                resp_bank    <= rd_id_M1;
            end else begin
                resp_valid   <= 1'b0;
            end
        end
    end

    // 從對應 bank 把資料 MUX 出來
    wire [7:0] resp_data =
        (resp_bank == 2'd0) ? fifo_dout[0] :
        (resp_bank == 2'd1) ? fifo_dout[1] :
        (resp_bank == 2'd2) ? fifo_dout[2] :
                               fifo_dout[3];

    // ==========================================================
    //  輸出到兩個 master
    // ==========================================================
    assign data_out_M0 = (resp_valid && ~resp_from_m1) ? resp_data : 8'd0;
    assign data_out_M1 = (resp_valid &&  resp_from_m1) ? resp_data : 8'd0;

    assign valid_M0    = resp_valid && ~resp_from_m1;
    assign valid_M1    = resp_valid &&  resp_from_m1;

endmodule
