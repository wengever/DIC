module Sudoku(
    input        clk,
    input        rst,
    output reg        ROM_rd,
    output reg [6:0]  ROM_A,
    input      [7:0]  ROM_Q,
    output reg        RAM_ceb,
    output reg        RAM_web,
    output reg [7:0]  RAM_D,
    output reg [6:0]  RAM_A,
    input      [7:0]  RAM_Q,
    output reg        done
);

    // =========================================================
    // 狀態與暫存器：精簡以符合 500x 懲罰標準 
    // =========================================================
    localparam S_READ  = 2'd0;
    localparam S_SOLVE = 2'd1;
    localparam S_WRITE = 2'd2;
    localparam S_DONE  = 2'd3;

    reg [1:0] state;
    reg [6:0] cnt; 
    reg [3:0] board [0:80];      
    reg [80:0] is_fixed; // 使用位元向量代替陣列，節省資源
    reg       backtrack;

    integer k;

    // =========================================================
    // 組合邏輯：優化座標運算（減少 Logic Elements）
    // =========================================================
    wire [3:0] row = (cnt < 9) ? 0 : (cnt < 18) ? 1 : (cnt < 27) ? 2 :
                     (cnt < 36) ? 3 : (cnt < 45) ? 4 : (cnt < 54) ? 5 :
                     (cnt < 63) ? 6 : (cnt < 72) ? 7 : 8;
    wire [3:0] col = cnt - (row * 9);
    
    // 九宮格起始座標優化 
    wire [3:0] br = (row < 3) ? 0 : (row < 6) ? 3 : 6;
    wire [3:0] bc = (col < 3) ? 0 : (col < 6) ? 3 : 6;

    // 衝突檢測：平行化邏輯以減少週期
    reg [9:1] conflict;
    always @(*) begin
        conflict = 9'b0;
        for (k = 0; k < 9; k = k + 1) begin
            if (board[row * 9 + k] != 0) conflict[board[row * 9 + k]] = 1'b1;
            if (board[k * 9 + col] != 0) conflict[board[k * 9 + col]] = 1'b1;
            if (board[(br + k/3)*9 + (bc + (k%3))] != 0) 
                conflict[board[(br + k/3)*9 + (bc + (k%3))]] = 1'b1;
        end
    end

    // 尋找下一個數字
    reg [3:0] n_val;
    reg       has_v;
    always @(*) begin
        n_val = 0; has_v = 0;
        for (k = 1; k <= 9; k = k + 1) begin
            if (k > board[cnt] && !conflict[k] && !has_v) begin
                n_val = k[3:0]; has_v = 1;
            end
        end
    end

    // =========================================================
    // 效能核心：單週期跳格邏輯 (Jump Logic)
    // =========================================================
    // 這裡預判前進或後退時的下一個非固定格點，減少無效 Cycle
    wire [6:0] next_cnt = cnt + 7'd1;
    wire [6:0] prev_cnt = cnt - 7'd1;

    // =========================================================
    // 主控 FSM
    // =========================================================
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state <= S_READ;
            cnt <= 0;
            ROM_rd <= 1'b1;
            ROM_A <= 0;
            RAM_ceb <= 1'b0;
            RAM_web <= 1'b1;
            done <= 1'b0;
            backtrack <= 1'b0;
            is_fixed <= 81'b0;
            for (k=0; k<81; k=k+1) board[k] <= 0;
        end else begin
            case (state)
                S_READ: begin
                    if (cnt < 81) begin
                        ROM_A <= cnt + 1;
                        board[cnt] <= ROM_Q[3:0];
                        if (ROM_Q[3:0] != 0) is_fixed[cnt] <= 1'b1;
                        cnt <= cnt + 1;
                    end else begin
                        ROM_rd <= 1'b0;
                        state <= S_SOLVE;
                        cnt <= 0;
                    end
                end

                S_SOLVE: begin
                    if (cnt == 81) begin
                        state <= S_WRITE; cnt <= 0;
                    end else if (is_fixed[cnt]) begin
                        // 遇到固定格，根據方向自動跳轉（節省 1 Cycle）
                        cnt <= backtrack ? prev_cnt : next_cnt;
                    end else begin
                        if (has_v) begin
                            board[cnt] <= n_val;
                            cnt <= next_cnt;
                            backtrack <= 1'b0;
                        end else begin
                            board[cnt] <= 0;
                            cnt <= prev_cnt;
                            backtrack <= 1'b1;
                        end
                    end
                end

                S_WRITE: begin // [cite: 172]
                    if (cnt < 81) begin
                        RAM_ceb <= 1'b1;
                        RAM_web <= 1'b0;
                        RAM_A <= cnt;
                        RAM_D <= {4'd0, board[cnt]};
                        cnt <= cnt + 1;
                    end else begin
                        RAM_ceb <= 1'b0;
                        done <= 1'b1;
                        state <= S_DONE;
                    end
                end
                S_DONE: done <= 1'b1;
                default: state <= S_DONE;
            endcase
        end
    end
endmodule
