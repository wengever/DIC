module NTT (
    input  wire        clk,
    input  wire        rst,

    input  wire        input_valid,
    output reg         input_ready,
    input  wire [22:0] input_data,

    output reg  [7:0]  tf_addr,
    input  wire [22:0] tf_data,

    output reg         output_valid,
    output reg  [22:0] output_data
);

    localparam N   = 256;
    localparam LAT = 3; // RAM(1) + BU(2)

    // =====================================================
    // RAM (single write domain!)
    // =====================================================
    reg  [22:0] w_mem [0:N-1];

    reg  [7:0]  rd_a, rd_b;
    reg  [7:0]  wr_a, wr_b;
    reg         we_a, we_b;
    reg  [22:0] din_a, din_b;

    wire [22:0] dout_a = w_mem[rd_a];
    wire [22:0] dout_b = w_mem[rd_b];

    always @(posedge clk) begin
        if (we_a) w_mem[wr_a] <= din_a;
        if (we_b) w_mem[wr_b] <= din_b;
    end

    // =====================================================
    // BU
    // =====================================================
    reg  [22:0] z_reg;
    wire [22:0] bu_y0, bu_y1;

    BU u_bu (
        .clk(clk),
        .rst(rst),
        .a(dout_a),
        .b(dout_b),
        .w(z_reg),
        .y0(bu_y0),
        .y1(bu_y1)
    );

    // =====================================================
    // pipeline tags
    // =====================================================
    reg [7:0] j_pipe   [0:LAT-1];
    reg [7:0] len_pipe [0:LAT-1];
    reg       v_pipe   [0:LAT-1];
    integer i;

    // =====================================================
    // loop / control
    // =====================================================
    reg [7:0] len, start;
    reg [7:0] j_issue, j_end;
    reg       issue_toggle;
    reg [1:0] drain_cnt;
    reg [7:0] m;
    reg [7:0] cnt;

    // FSM
    localparam S_IDLE        = 4'd0;
    localparam S_LOAD        = 4'd1;
    localparam S_INIT        = 4'd2;
    localparam S_BLOCKZ_REQ  = 4'd3;
    localparam S_BLOCKZ_CAP  = 4'd4;
    localparam S_RUN         = 4'd5;
    localparam S_DRAIN       = 4'd6;
    localparam S_OUT         = 4'd7;

    reg [3:0] state;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state        <= S_IDLE;
            input_ready  <= 0;
            output_valid <= 0;
            tf_addr <= 0;
            z_reg   <= 0;
            m <= 0;
            len <= 0;
            start <= 0;
            cnt <= 0;
            we_a <= 0; we_b <= 0;
            for (i=0;i<LAT;i=i+1) v_pipe[i] <= 0;
        end else begin
            // defaults
            we_a <= 0;
            we_b <= 0;
            output_valid <= 0;

            // pipeline shift
            for (i=LAT-1;i>0;i=i-1) begin
                v_pipe[i]   <= v_pipe[i-1];
                j_pipe[i]   <= j_pipe[i-1];
                len_pipe[i] <= len_pipe[i-1];
            end
            v_pipe[0] <= 0;

            // writeback
            if (v_pipe[LAT-1]) begin
                we_a  <= 1;
                we_b  <= 1;
                wr_a  <= j_pipe[LAT-1];
                wr_b  <= j_pipe[LAT-1] + len_pipe[LAT-1];
                din_a <= bu_y0;
                din_b <= bu_y1;
            end

            case (state)

            // ---------------------------------------------
            S_IDLE: begin
                input_ready <= 1;
                cnt <= 0;
                if (input_valid) state <= S_LOAD;
            end

            // ---------------------------------------------
            // ★ FIXED: LOAD uses we/addr/din
            S_LOAD: begin
                if (input_valid) begin
                    we_a  <= 1;
                    wr_a  <= cnt;
                    din_a <= input_data;

                    cnt <= cnt + 1;
                    if (cnt == 8'd255) begin
                        input_ready <= 0;
                        state <= S_INIT;
                    end
                end
            end

            // ---------------------------------------------
            S_INIT: begin
                m <= 0;
                len <= 128;
                start <= 0;
                for (i=0;i<LAT;i=i+1) v_pipe[i] <= 0;
                state <= S_BLOCKZ_REQ;
            end

            // ---------------------------------------------
            S_BLOCKZ_REQ: begin
                m <= m + 1;
                tf_addr <= m + 1;
                state <= S_BLOCKZ_CAP;
            end

            // ---------------------------------------------
            S_BLOCKZ_CAP: begin
                z_reg <= tf_data;
                j_issue <= start;
                j_end   <= start + len;
                issue_toggle <= 0;
                state <= S_RUN;
            end

            // ---------------------------------------------
            S_RUN: begin
                issue_toggle <= ~issue_toggle;

                if (j_issue < j_end && issue_toggle) begin
                    rd_a <= j_issue;
                    rd_b <= j_issue + len;

                    j_pipe[0]   <= j_issue;
                    len_pipe[0] <= len;
                    v_pipe[0]   <= 1;

                    j_issue <= j_issue + 1;
                end

                if (j_issue == j_end) begin
                    drain_cnt <= 0;
                    state <= S_DRAIN;
                end
            end

            // ---------------------------------------------
            S_DRAIN: begin
                drain_cnt <= drain_cnt + 1;
                if (drain_cnt == LAT-1) begin
                    start <= start + (len << 1);
                    if (start + (len << 1) < N)
                        state <= S_BLOCKZ_REQ;
                    else begin
                        len <= len >> 1;
                        start <= 0;
                        if (len > 1)
                            state <= S_BLOCKZ_REQ;
                        else begin
                            cnt <= 0;
                            state <= S_OUT;
                        end
                    end
                end
            end

            // ---------------------------------------------
            S_OUT: begin
                output_valid <= 1;
                output_data  <= w_mem[cnt];
                if (cnt == 8'd255)
                    state <= S_IDLE;
                else
                    cnt <= cnt + 1;
            end

            endcase
        end
    end
endmodule
