module montgomery_reduction (
    input  logic                clk,    
    input  logic signed [31:0]  a,      // Input
    output logic signed [15:0]  result  // Output (Sau 2 chu kỳ)
);

    localparam signed [15:0] KYBER_Q = 3329;
    localparam signed [15:0] MONT_QINV = -3327; // Q^-1 mod 2^16

    // --- STAGE 1: Tính m = a * Q' ---
    logic signed [31:0] a_reg;
    
    // Ép Quartus dùng khối DSP cứng cho phép nhân này để đạt tốc độ cao
    (* multstyle = "dsp" *) logic signed [15:0] m_reg; 

    always_ff @(posedge clk) begin
        // Phép nhân thứ 1: m = a * QINV
        // Chỉ lấy 16 bit thấp (mod 2^16)
        m_reg <= signed'(a[15:0]) * MONT_QINV;
        
        // Lưu giữ giá trị 'a' để dùng cho stage sau
        a_reg <= a;
    end

    // --- STAGE 2: Tính t = m*Q và Result ---
    // t = m * Q
    // u = a - t
    // res = u >> 16
    
    always_ff @(posedge clk) begin
        // Phép nhân thứ 2 và Phép trừ
        // Quartus sẽ tự động gộp các phép tính này vào khối DSP nếu có thể
        logic signed [31:0] t;
        t = m_reg * KYBER_Q;
        
        // Kết quả cuối cùng
        result <= (a_reg - t) >>> 16; 
    end

endmodule