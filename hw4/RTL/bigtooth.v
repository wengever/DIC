//======================================================
//  Four-Bank FIFO Interface
//  - 4 banks, each is 8x32 FIFO_sync
//  - 2 masters (M0, M1)
//  - Round-Robin arbitration
//  - LRU-based write bank selection
//  - Read based on rd_id_M* with 1-cycle latency
//======================================================
module FourBankFIFO (
    input              clk,
    input              rst,

    // Master 0
    input              wr_en_M0,
    input              rd_en_M0,
    input       [7:0]  data_in_M0,
    input       [1:0]  rd_id_M0,
    output      [7:0]  data_out_M0,
    output             valid_M0,

    // Master 1
    input              wr_en_M1,
    input              rd_en_M1,
    input       [7:0]  data_in_M1,
    input       [1:0]  rd_id_M1,
    output      [7:0]  data_out_M1,
    output             valid_M1
);

    // --------------------------------------------------
    //  Bank FIFO instances
    // --------------------------------------------------
    wire [7:0] dout_b0, dout_b1, dout_b2, dout_b3;
    wire       full_b0, full_b1, full_b2, full_b3;
    wire       empty_b0, empty_b1, empty_b2, empty_b3;

    reg        wr_en_b0, wr_en_b1, wr_en_b2, wr_en_b3;
    reg  [7:0] din_bank;   // 共用寫入資料匯流排

    reg        rd_en_b0, rd_en_b1, rd_en_b2, rd_en_b3;

    // Bank 0
    FIFO_sync u_fifo0 (
        .clk      (clk),
        .rst      (rst),
        .wr_en    (wr_en_b0),
        .rd_en    (rd_en_b0),
        .data_in  (din_bank),
        .full     (full_b0),
        .empty    (empty_b0),
        .data_out (dout_b0)
    );

    // Bank 1
    FIFO_sync u_fifo1 (
        .clk      (clk),
        .rst      (rst),
        .wr_en    (wr_en_b1),
        .rd_en    (rd_en_b1),
        .data_in  (din_bank),
        .full     (full_b1),
        .empty    (empty_b1),
        .data_out (dout_b1)
    );

    // Bank 2
    FIFO_sync u_fifo2 (
        .clk      (clk),
        .rst      (rst),
        .wr_en    (wr_en_b2),
        .rd_en    (rd_en_b2),
        .data_in  (din_bank),
        .full     (full_b2),
        .empty    (empty_b2),
        .data_out (dout_b2)
    );

    // Bank 3
    FIFO_sync u_fifo3 (
        .clk      (clk),
        .rst      (rst),
        .wr_en    (wr_en_b3),
        .rd_en    (rd_en_b3),
        .data_in  (din_bank),
        .full     (full_b3),
        .empty    (empty_b3),
        .data_out (dout_b3)
    );

    // --------------------------------------------------
    //  Request classification & Round-Robin arbitration
    // --------------------------------------------------
    // 一個 master 在同一 cycle 只允許「寫」或「讀」其中一種
    wire M0_write_req = wr_en_M0;
    wire M0_read_req  = rd_en_M0 && !wr_en_M0;

    wire M1_write_req = wr_en_M1;
    wire M1_read_req  = rd_en_M1 && !wr_en_M1;

    wire M0_req = M0_write_req || M0_read_req;
    wire M1_req = M1_write_req || M1_read_req;

    reg  last_grant;     // 0: 上次是 M0, 1: 上次是 M1
    wire both_req = M0_req & M1_req;

    reg  grant_M0, grant_M1;

    // combinational grant
    always @(*) begin
        grant_M0 = 1'b0;
        grant_M1 = 1'b0;

        if (both_req) begin
            // Round-Robin: 輪流給不同 master
            if (last_grant == 1'b1)
                grant_M0 = 1'b1;
            else
                grant_M1 = 1'b1;
        end else if (M0_req) begin
            grant_M0 = 1'b1;
        end else if (M1_req) begin
            grant_M1 = 1'b1;
        end
    end

    // update last_grant
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            last_grant <= 1'b1; // reset 後第一次兩者同時來 → 先給 M0
        end else begin
            if (grant_M0)
                last_grant <= 1'b0;
            else if (grant_M1)
                last_grant <= 1'b1;
        end
    end

    // --------------------------------------------------
    //  LRU policy for write bank selection
    //  - 4 banks，使用 age[0..3] 表示「多久沒被寫」(0=最新, 3=最久)
    //  - LRU = age 最大的 bank
    // --------------------------------------------------
    reg [1:0] age_b0, age_b1, age_b2, age_b3;  // 0 ~ 3

    // 初始化：bank0 最久沒用 → LRU 先選它
    // age_b0 = 3, age_b1 = 2, age_b2 = 1, age_b3 = 0
    wire [1:0] lru_bank;
    reg  [1:0] lru_sel;

    // 選出 age 最大的 bank 當 LRU
    always @(*) begin
        lru_sel = 2'd0;
        if (age_b1 > age_b0) lru_sel = 2'd1;
        if ((lru_sel == 2'd0 && age_b2 > age_b0) ||
            (lru_sel == 2'd1 && age_b2 > age_b1)) lru_sel = 2'd2;
        if ((lru_sel == 2'd0 && age_b3 > age_b0) ||
            (lru_sel == 2'd1 && age_b3 > age_b1) ||
            (lru_sel == 2'd2 && age_b3 > age_b2)) lru_sel = 2'd3;
    end

    assign lru_bank = lru_sel;

    // 取得 LRU bank 的 full flag
    wire lru_full = (lru_bank == 2'd0) ? full_b0 :
                    (lru_bank == 2'd1) ? full_b1 :
                    (lru_bank == 2'd2) ? full_b2 :
                                         full_b3 ;

    // 寫入成功旗標 + 寫入 bank index
    wire write_M0 = grant_M0 & M0_write_req & ~lru_full;
    wire write_M1 = grant_M1 & M1_write_req & ~lru_full;
    wire do_write = write_M0 | write_M1;

    wire [1:0] write_bank = lru_bank;

    // age 更新邏輯（只有在成功寫入時更新）
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            age_b0 <= 2'd3;
            age_b1 <= 2'd2;
            age_b2 <= 2'd1;
            age_b3 <= 2'd0;
        end else if (do_write) begin
            // 一旦某 bank 被寫入：它 age=0，其它 bank age+1 (最多到3)
            case (write_bank)
                2'd0: begin
                    age_b0 <= 2'd0;
                    age_b1 <= (age_b1 == 2'd3) ? 2'd3 : age_b1 + 2'd1;
                    age_b2 <= (age_b2 == 2'd3) ? 2'd3 : age_b2 + 2'd1;
                    age_b3 <= (age_b3 == 2'd3) ? 2'd3 : age_b3 + 2'd1;
                end
                2'd1: begin
                    age_b1 <= 2'd0;
                    age_b0 <= (age_b0 == 2'd3) ? 2'd3 : age_b0 + 2'd1;
                    age_b2 <= (age_b2 == 2'd3) ? 2'd3 : age_b2 + 2'd1;
                    age_b3 <= (age_b3 == 2'd3) ? 2'd3 : age_b3 + 2'd1;
                end
                2'd2: begin
                    age_b2 <= 2'd0;
                    age_b0 <= (age_b0 == 2'd3) ? 2'd3 : age_b0 + 2'd1;
                    age_b1 <= (age_b1 == 2'd3) ? 2'd3 : age_b1 + 2'd1;
                    age_b3 <= (age_b3 == 2'd3) ? 2'd3 : age_b3 + 2'd1;
                end
                2'd3: begin
                    age_b3 <= 2'd0;
                    age_b0 <= (age_b0 == 2'd3) ? 2'd3 : age_b0 + 2'd1;
                    age_b1 <= (age_b1 == 2'd3) ? 2'd3 : age_b1 + 2'd1;
                    age_b2 <= (age_b2 == 2'd3) ? 2'd3 : age_b2 + 2'd1;
                end
            endcase
        end
    end

    // --------------------------------------------------
    //  Write control to banks
    // --------------------------------------------------
    always @(*) begin
        // default：全部不寫
        wr_en_b0 = 1'b0;
        wr_en_b1 = 1'b0;
        wr_en_b2 = 1'b0;
        wr_en_b3 = 1'b0;
        din_bank = 8'd0;

        if (do_write) begin
            // 決定寫入資料來源
            if (write_M0)
                din_bank = data_in_M0;
            else if (write_M1)
                din_bank = data_in_M1;

            // 根據 LRU 決定要寫到哪一個 bank
            case (write_bank)
                2'd0: wr_en_b0 = 1'b1;
                2'd1: wr_en_b1 = 1'b1;
                2'd2: wr_en_b2 = 1'b1;
                2'd3: wr_en_b3 = 1'b1;
            endcase
        end
    end

    // --------------------------------------------------
    //  Read control & 1-cycle latency to masters
    // --------------------------------------------------
    // 先根據 rd_id 判斷欲讀取 bank 是否為 empty
    wire M0_bank_empty = (rd_id_M0 == 2'd0) ? empty_b0 :
                         (rd_id_M0 == 2'd1) ? empty_b1 :
                         (rd_id_M0 == 2'd2) ? empty_b2 :
                                              empty_b3 ;

    wire M1_bank_empty = (rd_id_M1 == 2'd0) ? empty_b0 :
                         (rd_id_M1 == 2'd1) ? empty_b1 :
                         (rd_id_M1 == 2'd2) ? empty_b2 :
                                              empty_b3 ;

    wire read_M0 = grant_M0 & M0_read_req & ~M0_bank_empty;
    wire read_M1 = grant_M1 & M1_read_req & ~M1_bank_empty;
    wire do_read = read_M0 | read_M1;

    // 對各 bank 的 rd_en（同一個 cycle 只能對某一 bank 讀一次）
    always @(*) begin
        rd_en_b0 = 1'b0;
        rd_en_b1 = 1'b0;
        rd_en_b2 = 1'b0;
        rd_en_b3 = 1'b0;

        if (read_M0) begin
            case (rd_id_M0)
                2'd0: rd_en_b0 = 1'b1;
                2'd1: rd_en_b1 = 1'b1;
                2'd2: rd_en_b2 = 1'b1;
                2'd3: rd_en_b3 = 1'b1;
            endcase
        end else if (read_M1) begin
            case (rd_id_M1)
                2'd0: rd_en_b0 = 1'b1;
                2'd1: rd_en_b1 = 1'b1;
                2'd2: rd_en_b2 = 1'b1;
                2'd3: rd_en_b3 = 1'b1;
            endcase
        end
    end

    // --- read response pipeline (1-cycle latency to masters) ---
    reg        resp_valid;
    reg        resp_master;   // 0: M0, 1: M1
    reg  [1:0] resp_bank;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            resp_valid  <= 1'b0;
            resp_master <= 1'b0;
            resp_bank   <= 2'd0;
        end else begin
            // 這一 cycle 是否有新的讀取被接受
            if (read_M0) begin
                resp_valid  <= 1'b1;
                resp_master <= 1'b0;
                resp_bank   <= rd_id_M0;
            end else if (read_M1) begin
                resp_valid  <= 1'b1;
                resp_master <= 1'b1;
                resp_bank   <= rd_id_M1;
            end else begin
                resp_valid  <= 1'b0;
            end
        end
    end

    // 將 bank data_out 根據 resp_bank MUX 出來
    wire [7:0] resp_data =
        (resp_bank == 2'd0) ? dout_b0 :
        (resp_bank == 2'd1) ? dout_b1 :
        (resp_bank == 2'd2) ? dout_b2 :
                              dout_b3 ;

    // 輸出給 Master 端
    assign data_out_M0 = (resp_valid && (resp_master == 1'b0)) ? resp_data : 8'd0;
    assign data_out_M1 = (resp_valid && (resp_master == 1'b1)) ? resp_data : 8'd0;

    assign valid_M0 = resp_valid && (resp_master == 1'b0);
    assign valid_M1 = resp_valid && (resp_master == 1'b1);

endmodule
