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
    localparam S_IDLE   = 3'd0;
    localparam S_LOAD   = 3'd1;
    localparam S_INIT   = 3'd2;
    localparam S_LDZ    = 3'd3; // set tf_addr (new block)
    localparam S_WAITZ  = 3'd4; // wait tf_data (ROM latency)
    localparam S_BUT    = 3'd5; // butterflies in block
    localparam S_OUT    = 3'd6;

    reg [2:0] state;

    // =====================================================
    // counters (對照 pseudo-code)
    // =====================================================
    reg [7:0] cnt;      // for load/output
    reg [7:0] len;      // len = 128,64,...,1
    reg [7:0] start;    // block start
    reg [7:0] j;        // j = start .. start+len-1
    reg [7:0] m;        // twiddle index (global)

    // =====================================================
    // twiddle factor latched per block
    // =====================================================
    reg [22:0] z_reg;

    // =====================================================
    // BU
    // =====================================================
    wire [22:0] bu_A, bu_B;

    BU bu (
        .X (w[j]),
        .Y (w[j + len]),
        .TF(z_reg),
        .A (bu_A),
        .B (bu_B)
    );

    integer i;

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
        end
        else begin
            case (state)

            // =================================================
            // IDLE
            // =================================================
            S_IDLE: begin
                input_ready  <= 1'b1;
                output_valid <= 1'b0;

                cnt   <= 0;
                len   <= 0;
                start <= 0;
                j     <= 0;
                m     <= 0;
                tf_addr <= 0;

                if (input_valid)
                    state <= S_LOAD;
            end

            // =================================================
            // LOAD 256 inputs
            // =================================================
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

            // =================================================
            // INIT NTT
            // =================================================
            S_INIT: begin
                len   <= 8'd128;
                start <= 8'd0;
                j     <= 8'd0;
                m     <= 8'd0;
                state <= S_LDZ;
            end

            // =================================================
            // Load z for a NEW block
            // 對應 pseudo-code:
            //   m <- m + 1
            //   z <- zetas[m]
            // =================================================
            S_LDZ: begin
                m <= m + 1;
                tf_addr <= m + 1;   // zetas[m]
                state <= S_WAITZ;
            end

            // =================================================
            // WAIT one cycle for TF_ROM
            // =================================================
            S_WAITZ: begin
                z_reg <= tf_data;   // latch z for this block
                state <= S_BUT;
            end

            // =================================================
            // Butterflies in one block
            // for j = start .. start+len-1
            // =================================================
            S_BUT: begin
                w[j]       <= bu_A;
                w[j + len] <= bu_B;

                if (j + 1 < start + len) begin
                    j <= j + 1;
                end
                else begin
                    // next block
                    start <= start + (len << 1);
                    j <= start + (len << 1);

                    if (start + (len << 1) < N) begin
                        state <= S_LDZ;   // new block -> new z
                    end
                    else begin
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

            // =================================================
            // OUTPUT 256 results
            // =================================================
            S_OUT: begin
                output_valid <= 1'b1;
                output_data  <= w[cnt];

                if (cnt == 8'd255) begin
                    cnt <= 0;
                    state <= S_IDLE; // 下一拍才關 output_valid
                end
                else begin
                    cnt <= cnt + 1;
                end
            end

            endcase
        end
    end

endmodule
