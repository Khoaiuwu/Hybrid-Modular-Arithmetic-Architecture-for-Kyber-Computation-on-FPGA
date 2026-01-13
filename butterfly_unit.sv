module butterfly_unit (
    input  logic                clk,
    input  logic                rst_n,
    input  logic                mode,
    input  logic                is_scaling, 
    input  logic signed [15:0]  a_in,
    input  logic signed [15:0]  b_in,
    input  logic signed [15:0]  w_in,
  
    output logic signed [15:0]  out_1,
    output logic signed [15:0]  out_2
);
    // --- STAGE 1 ---
    logic signed [15:0] s1_a, s1_b, s1_w;
    // [FIXED] Đã thêm s1_scale để truyền tín hiệu scaling vào pipeline
    logic               s1_mode, s1_scale; 
    always_ff @(posedge clk) begin
        s1_a <= a_in; s1_b <= b_in; s1_w <= w_in; 
        s1_mode <= mode; s1_scale <= is_scaling;
    end

    // --- STAGE 2 ---
    logic signed [31:0] s2_mult_bw;
    logic signed [15:0] s2_a, s2_b, s2_w;
    logic               s2_mode, s2_scale;
    always_ff @(posedge clk) begin
        (* multstyle = "dsp" *) s2_mult_bw <= s1_b * s1_w;
        s2_a <= s1_a; s2_b <= s1_b; s2_w <= s1_w; 
        s2_mode <= s1_mode; s2_scale <= s1_scale;
    end

    // --- STAGE 3-4 ---
    logic signed [15:0] s4_mont_bw;
    montgomery_reduction mont_u1 (.clk(clk), .a(s2_mult_bw), .result(s4_mont_bw));

    logic signed [15:0] dly_a[0:1], dly_b[0:1], dly_w[0:1];
    logic               dly_mode[0:1], dly_scale[0:1];
    always_ff @(posedge clk) begin
        dly_a[0] <= s2_a; dly_a[1] <= dly_a[0];
        dly_b[0] <= s2_b; dly_b[1] <= dly_b[0];
        dly_w[0] <= s2_w; dly_w[1] <= dly_w[0];
        dly_mode[0]<= s2_mode; dly_mode[1]<= dly_mode[0];
        dly_scale[0]<=s2_scale; dly_scale[1]<=dly_scale[0];
    end
    
    logic signed [15:0] s4_a, s4_b, s4_w;
    logic               s4_mode, s4_scale;
    assign s4_a = dly_a[1]; assign s4_b = dly_b[1]; assign s4_w = dly_w[1];
    assign s4_mode = dly_mode[1]; assign s4_scale = dly_scale[1];

    // --- STAGE 5 ---
    logic signed [15:0] s5_add, s5_sub, s5_w;
    logic               s5_mode, s5_scale;
    logic signed [15:0] s4_op2;
    assign s4_op2 = (s4_mode == 1'b0) ? s4_mont_bw : s4_b;

    always_ff @(posedge clk) begin
        s5_add <= s4_a + s4_op2;
        s5_sub <= s4_a - s4_op2;
        s5_w   <= s4_w;
        s5_mode <= s4_mode; s5_scale <= s4_scale;
    end

    // --- STAGE 6 ---
    logic signed [31:0] s6_mult_diff;
    logic signed [15:0] s6_add, s6_sub;
    logic               s6_mode, s6_scale;
    always_ff @(posedge clk) begin
        (* multstyle = "dsp" *) s6_mult_diff <= s5_sub * s5_w;
        s6_add <= s5_add; s6_sub <= s5_sub;
        s6_mode <= s5_mode; s6_scale <= s5_scale;
    end

    // --- STAGE 7-8 ---
    logic signed [15:0] s8_barrett_sum_out, s8_barrett_sub_out, s8_mont2_out;
    barrett_reduction bar_u      (.clk(clk), .a(s6_add), .result(s8_barrett_sum_out));
    barrett_reduction bar_u_sub  (.clk(clk), .a(s6_sub), .result(s8_barrett_sub_out));
    montgomery_reduction mont_u2 (.clk(clk), .a(s6_mult_diff), .result(s8_mont2_out));

    // [FIXED] Pipeline s4_mont_bw xuống Stage 9
    // Đã sửa thành [0:3] (4 chu kỳ) để khớp với nhánh tính toán
    logic signed [15:0] pipe_mont_bw [0:3];
    always_ff @(posedge clk) begin
        pipe_mont_bw[0] <= s4_mont_bw;
        for(int i=1; i<4; i++) pipe_mont_bw[i] <= pipe_mont_bw[i-1];
    end
    
    logic signed [15:0] s8_mont_bw_delayed; 
    assign s8_mont_bw_delayed = pipe_mont_bw[3]; 

    logic dly_mode_final[0:1], dly_scale_final[0:1];
    always_ff @(posedge clk) begin
        dly_mode_final[0] <= s6_mode; dly_mode_final[1] <= dly_mode_final[0];
        dly_scale_final[0]<= s6_scale; dly_scale_final[1]<= dly_scale_final[0];
    end

    // --- STAGE 9 ---
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_1 <= 0; out_2 <= 0;
        end else begin
            if (dly_scale_final[1]) begin
                // [SCALING MODE]
                out_1 <= s8_mont2_out + s8_mont_bw_delayed;
                out_2 <= s8_mont_bw_delayed;
            end else begin
                // NORMAL MODE
                out_1 <= s8_barrett_sum_out;
                if (dly_mode_final[1] == 1'b0) out_2 <= s8_barrett_sub_out; 
                else                           out_2 <= s8_mont2_out;
            end
        end
    end
endmodule