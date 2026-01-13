module address_generator (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start,
    input  logic        mode,      
    
    // Output cho BU 1 (Core 0)
    output logic [7:0]  addr0_a_read, addr0_b_read,
    output logic [7:0]  addr0_a_write, addr0_b_write,
    output logic [6:0]  rom0_addr,
    
    // Output cho BU 2 (Core 1)
    output logic [7:0]  addr1_a_read, addr1_b_read,
    output logic [7:0]  addr1_a_write, addr1_b_write,
    output logic [6:0]  rom1_addr,
    
    output logic        we_write,
    output logic        done,
    output logic        busy,
    output logic        layer_lsb,
    output logic        is_scaling,
    output logic        is_last_layer
);

    localparam int PAIRS_PER_LAYER = 64; 
    logic [3:0] layer_cnt;
    logic [6:0] bf_pair_cnt; // 0..63
    logic       is_running;
    logic [6:0] k_intt;

    assign is_scaling = (mode == 1'b1) && (layer_cnt == 7);
    assign layer_lsb = layer_cnt[0];
    assign is_last_layer = is_scaling;

    // --- FSM ---
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            is_running <= 0;
            layer_cnt <= 0; bf_pair_cnt <= 0; done <= 0;
            k_intt <= 127; // Reset k cho INTT
        end else begin
            if (start && !is_running) begin
                is_running <= 1;
                layer_cnt <= 0; bf_pair_cnt <= 0; done <= 0;
                k_intt <= 127;
            end else if (is_running) begin
                if (bf_pair_cnt == PAIRS_PER_LAYER - 1) begin
                    bf_pair_cnt <= 0;
                    if ((mode == 0 && layer_cnt == 6) || (mode == 1 && layer_cnt == 7)) begin
                        is_running <= 0; done <= 1;
                    end else begin
                        layer_cnt <= layer_cnt + 1;
                    end
                end else begin
                    bf_pair_cnt <= bf_pair_cnt + 1;
                end
                
                // [FIX] Logic giảm K cho INTT (Dual-Core)
                if (mode == 1 && !is_scaling) begin
                    logic [7:0] current_len;
                    current_len = 1 << (layer_cnt + 1);
                    // Core chạy nhanh gấp đôi, nên logic check index cũng phải nhân đôi
                    // Kiểm tra xem Core 1 (index lẻ) có chạm mốc đổi k hay không
                    // index của Core 1 là: (bf_pair_cnt * 2 + 1)
                    if (((bf_pair_cnt * 2 + 1) & (current_len - 1)) == (current_len - 1)) begin
                        k_intt <= k_intt - 1;
                    end
                    // Lưu ý: Ở Layer 0 (len=2), k sẽ giảm liên tục mỗi clock -> Đúng!
                end
            end else begin
                done <= 0;
            end
        end
    end
    
    assign busy = is_running;

    // --- Function sinh địa chỉ ---
    function void calc_addr(
        input int index, input int layer, input logic mode, input logic scaling, 
        input logic [6:0] k_val,
        output logic [7:0] a, output logic [7:0] b, output logic [6:0] r_addr
    );
        logic [7:0] len, start_idx, j;
        if (scaling) begin
            a = {index[6:0], 1'b0}; b = {index[6:0], 1'b1}; r_addr = 0;
        end else if (mode == 0) begin // NTT
            len = 8'd128 >> layer;
            j = index & (len - 1);
            start_idx = (index & ~(len - 1)) << 1;
            a = start_idx + j; b = start_idx + j + len;
            r_addr = (1 << layer) + (index >> (7 - layer));
        end else begin // INTT
            len = 1 << (layer + 1);
            j = index & (len - 1);
            start_idx = (index & ~(len - 1)) << 1;
            a = start_idx + j; b = start_idx + j + len;
            // [FIX] Map k_intt vào rom_addr
            r_addr = k_val; 
        end
    endfunction

// ============================================================
    // [FIXED] Logic sinh địa chỉ cho 2 Core (Sửa lỗi INTT Layer 0)
    // ============================================================
    logic [6:0] k_val_core1;

    always_comb begin
        // Mặc định Core 1 dùng chung k với Core 0
        k_val_core1 = k_intt;

        // XỬ LÝ NGOẠI LỆ: INTT Layer 0 (len=2)
        // Tại đây, Core 1 xử lý cặp butterfly đi sau Core 0 một bước zeta
        // nên cần dùng hệ số k kế tiếp (tức là k - 1).
        // (Điều kiện !is_scaling để tránh ảnh hưởng logic nhân hệ số cuối cùng)
        if (mode == 1'b1 && layer_cnt == 0 && !is_scaling) begin
            k_val_core1 = k_intt - 1;
        end

        // --- Core 0 ---
        // Luôn dùng k_intt hiện tại
        calc_addr(bf_pair_cnt * 2, layer_cnt, mode, is_scaling, k_intt, 
                  addr0_a_read, addr0_b_read, rom0_addr);
        
        // --- Core 1 ---
        // Dùng k_val_core1 đã được tính toán ở trên
        calc_addr(bf_pair_cnt * 2 + 1, layer_cnt, mode, is_scaling, k_val_core1, 
                  addr1_a_read, addr1_b_read, rom1_addr);
    end

    // --- PIPELINE DELAY (10 Cycles) ---
    logic [7:0] dl0_a [0:9], dl0_b [0:9];
    logic [7:0] dl1_a [0:9], dl1_b [0:9]; // Thêm delay line cho Core 1
    logic       dl_we [0:9];
    
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for(int i=0; i<10; i++) begin 
                dl0_a[i]<=0; dl0_b[i]<=0; dl1_a[i]<=0; dl1_b[i]<=0; dl_we[i]<=0; 
            end
        end else begin
            dl0_a[0] <= addr0_a_read; dl0_b[0] <= addr0_b_read;
            dl1_a[0] <= addr1_a_read; dl1_b[0] <= addr1_b_read; // Input Core 1
            dl_we[0] <= is_running;
            
            for(int i=1; i<10; i++) begin
                dl0_a[i] <= dl0_a[i-1]; dl0_b[i] <= dl0_b[i-1];
                dl1_a[i] <= dl1_a[i-1]; dl1_b[i] <= dl1_b[i-1]; // Shift Core 1
                dl_we[i] <= dl_we[i-1];
            end
        end
    end

    assign addr0_a_write = dl0_a[9]; assign addr0_b_write = dl0_b[9];
    assign addr1_a_write = dl1_a[9]; assign addr1_b_write = dl1_b[9]; // Output Core 1
    assign we_write      = dl_we[9];

endmodule