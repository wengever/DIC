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

    localparam N = 256;

    // =====================================================
    // memory
    // =====================================================
    reg [22:0] w [0:N-1];

    // =====================================================
    // FSM
    // =====================================================
    localparam S_IDLE       = 4'd0;
    localparam S_LOAD       = 4'd1;
    localparam S_INIT       = 4'd2;
    localparam S_LDZ        = 4'd3;
    localparam S_WAITZ      = 4'd4;
    localparam S_BUT_ISSUE  = 4'd5; // issue a,b,w
    localparam S_BUT_WAIT1  = 4'd6; // wait pipeline
    localparam S_BUT_WRITE  = 4'd7; // write y0,y1
    localparam S_OUT        = 4'd8;

    reg [3:0] state;

    // =====================================================
    // counters
    // =====================================================
    reg [7:0] cnt;      // load / output
    reg [7:0] len;      // 128,64,...,1
    reg [7:0] start;    // block start
    reg [7:0] j;        // j index
    reg [7:0] m;        // twiddle index

    // =====================================================
    // twiddle factor
    // =====================================================
    reg [22:0] z_reg;

    // =====================================================
    // BU
    // =====================================================
    wire [22:0] bu_y0, bu_y1;

    BU u_bu (
        .clk(clk),
        .rst(rst),
        .a(w[j]),
        .b(w[j + len]),
        .w(z_reg),
        .y0(bu_y0),
        .y1(bu_y1)
    );

    // =====================================================
    // FSM
    // =====================================================
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state        <= S_IDLE;
            input_ready  <= 1'b0;
            output_valid <= 1'b0;
            output_data  <= 23'd0;
            tf_addr      <= 8'd0;

            cnt   <= 0;
            len   <= 0;
            start <= 0;
            j     <= 0;
            m     <= 0;
            z_reg <= 0;
        end else begin
            case (state)

            // -----------------------------------------------
            // IDLE
            // -----------------------------------------------
            S_IDLE: begin
                input_ready  <= 1'b1;
                output_valid <= 1'b0;
                cnt <= 0;

                if (input_valid)
                    state <= S_LOAD;
            end

            // -----------------------------------------------
            // LOAD 256 inputs
            // -----------------------------------------------
            S_LOAD: begin
                if (input_valid) begin
                    w[cnt] <= input_data;
                    cnt <= cnt + 1;

                    if (cnt == 8'd255) begin
                        input_ready <= 1'b0;
                        state <= S_INIT;
                    end
                end
            end

            // -----------------------------------------------
            // INIT
            // -----------------------------------------------
            S_INIT: begin
                len   <= 8'd128;
                start <= 8'd0;
                j     <= 8'd0;
                m     <= 8'd0;
                state <= S_LDZ;
            end

            // -----------------------------------------------
            // Load twiddle factor for new block
            // -----------------------------------------------
            S_LDZ: begin
                m <= m + 1;
                tf_addr <= m + 1;
                state <= S_WAITZ;
            end

            S_WAITZ: begin
                z_reg <= tf_data;
                state <= S_BUT_ISSUE;
            end

            // -----------------------------------------------
            // Butterfly (2-cycle)
            // -----------------------------------------------
            S_BUT_ISSUE: begin
                // a,b,w are sampled by BU here
                state <= S_BUT_WAIT1;
            end

            S_BUT_WAIT1: begin
                // wait for Mul_Mod pipeline
                state <= S_BUT_WRITE;
            end

            S_BUT_WRITE: begin
                // write back results
                w[j]       <= bu_y0;
                w[j + len] <= bu_y1;

                if (j + 1 < start + len) begin
                    j <= j + 1;
                    state <= S_BUT_ISSUE;
                end else begin
                    // next block
                    start <= start + (len << 1);
                    j <= start + (len << 1);

                    if (start + (len << 1) < N) begin
                        state <= S_LDZ;
                    end else begin
                        // next stage
                        len   <= len >> 1;
                        start <= 0;
                        j     <= 0;

                        if (len > 1)
                            state <= S_LDZ;
                        else begin
                            cnt <= 0;
                            state <= S_OUT;
                        end
                    end
                end
            end

            // -----------------------------------------------
            // OUTPUT
            // -----------------------------------------------
            S_OUT: begin
                output_valid <= 1'b1;
                output_data  <= w[cnt];

                if (cnt == 8'd255) begin
                    cnt <= 0;
                    state <= S_IDLE;
                end else begin
                    cnt <= cnt + 1;
                end
            end

            endcase
        end
    end

endmodule
