module barrett_reduction (
    input  logic                clk,
    input  logic signed [15:0]  a,
    output logic signed [15:0]  result
);
    localparam signed [15:0] KYBER_Q = 3329;
    localparam signed [31:0] BARRETT_V = 20159;

    // --- STAGE 1 ---
    logic signed [31:0] product_reg;
    logic signed [15:0] a_reg;

    always_ff @(posedge clk) begin
        // Dùng DSP cho phép nhân này
        (* multstyle = "dsp" *) product_reg <= a * BARRETT_V;
        a_reg <= a; // Lưu 'a' để dùng cho bước sau
    end

    // --- STAGE 2 ---
    always_ff @(posedge clk) begin
        logic signed [31:0] t, quotient, remainder;
        
        t = product_reg + 32'sd33554432;
        quotient = t >>> 26;
        remainder = quotient * KYBER_Q;
        
        result <= a_reg - remainder[15:0];
    end

endmodule