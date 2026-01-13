`timescale 1ns/1ps

module tb_ntt_pingpong;

    // --- 1. Tín hiệu ---
    logic        clk, rst_n, start, mode, done, busy;
    logic        ext_we;
    logic [7:0]  ext_addr;
    logic signed [15:0] ext_data_in, ext_data_out;
    
    // Biến hỗ trợ kiểm tra
    integer i, errors;
    logic [15:0] golden_mem [0:255]; 
    logic signed [15:0] golden_val, hw_val, diff;

    // --- 2. Kết nối DUT (Device Under Test) ---
    top dut (
        .clk(clk), .rst_n(rst_n), .start(start), .mode(mode),
        .done(done), .busy(busy), 
        .ext_we(ext_we), .ext_addr(ext_addr),
        .ext_data_in(ext_data_in), .ext_data_out(ext_data_out)
    );

    // --- 3. Tạo Clock 100MHz ---
    always #5 clk = ~clk;

    // =========================================================
    // KHỐI 1: KỊCH BẢN CHẠY CHÍNH (MAIN TEST)
    // =========================================================
    initial begin
        // Load dữ liệu chuẩn
        $readmemh("golden_data.txt", golden_mem);

        // Khởi tạo
        clk = 0; rst_n = 0; start = 0;
        mode = 0;
        ext_we = 0; errors = 0;
        
        // Reset hệ thống
        #50 rst_n = 1;
        #20;

        // ---------------------------------------------------------
        // BƯỚC 1: NẠP DỮ LIỆU INPUT
        // ---------------------------------------------------------
        $display("\n=== [1] NAP DU LIEU INPUT (0..255) VAO RAM0 ===");
        for (i = 0; i < 256; i++) begin
            ext_we = 1;
            ext_addr = i; 
            ext_data_in = i; 
            @(posedge clk);
        end
        ext_we = 0; 
        #52;

        // ---------------------------------------------------------
        // BƯỚC 2: CHẠY NTT
        // ---------------------------------------------------------
        $display("=== [2] CHAY NTT ===");
        mode = 0; start = 1; @(posedge clk); start = 0;
        wait(done); 
        $display("   -> NTT Done!");
        #100;

        // ---------------------------------------------------------
        // BƯỚC 3: CHẠY INTT
        // ---------------------------------------------------------
        $display("=== [3] CHAY INTT ===");
        mode = 1; start = 1; @(posedge clk); start = 0;
        wait(done); 
        $display("   -> INTT Done!");
        #100;

        // ---------------------------------------------------------
        // BƯỚC 4: KIỂM TRA KẾT QUẢ
        // ---------------------------------------------------------
        $display("\n=== [4] KIEM TRA KET QUA TU RAM1/RAM0 (SAU SCALING) ===");
        
        for (i = 0; i < 256; i++) begin
            ext_addr = i;
            @(posedge clk); 
            @(posedge clk); 
            
            hw_val = signed'(ext_data_out);
            golden_val = signed'(golden_mem[i]);
            diff = hw_val - golden_val;
            
            // Chấp nhận sai số modulo (nếu có) hoặc sai số nhỏ +/- 5
            // Lưu ý: Nếu testbench trước đó đã pass thì đoạn này ok
            if ((diff < -5 || diff > 5) && (diff % 3329 != 0)) begin
                $display("[ERROR] Index %0d: Hardware=%d | Golden=%d", i, hw_val, golden_val);
                errors++;
            end
        end

        if (errors == 0) begin
            $display("\n*************************************************");
            $display("*** PING-PONG RAM ARCHITECTURE: PASSED !!!    ***");
            $display("*************************************************");
        end else begin
            $display("\n!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!");
            $display("!!! FAIL: CO %0d LOI SAI !!!", errors);
            $display("!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!");
        end

        $stop;
    end

    // =========================================================
    // KHỐI 2: MEMORY ACCESS LOGGER (Dùng để in bảng báo cáo)
    // =========================================================
    initial begin
        // Chờ đến khi reset xong
        wait(rst_n == 1);
        
        forever begin
            // Chờ tín hiệu bắt đầu tính toán (NTT hoặc INTT)
            @(posedge start);
            
            $display("\n==========================================================================================================");
            if (mode == 0) $display("MEMORY ACCESS TRACE: NTT MODE (Dual-Core Even/Odd Banking)");
            else           $display("MEMORY ACCESS TRACE: INTT MODE (Dual-Core Even/Odd Banking)");
            $display("==========================================================================================================");
            $display("| Cycle | Layer | Seq (Pair) || Core 0 (Addr A, B) | Bank (C0) || Core 1 (Addr A, B) | Bank (C1) |");
            $display("|-------|-------|------------||--------------------|-----------||--------------------|-----------|");

            // Vòng lặp in dữ liệu từng chu kỳ khi Core đang chạy
            while (busy || start) begin
                @(posedge clk);
                #1; // Chờ tín hiệu ổn định sau cạnh lên
                
                // Chỉ in khi Address Generator đang hoạt động
                // Dùng đường dẫn phân cấp (Hierarchical path) để lấy tín hiệu bên trong
                if (dut.core_busy_latch) begin
                    $display("| %5t |   %1d   |     %2d     ||      %3d, %3d      |   %4s    ||      %3d, %3d      |   %4s    |",
                        $time,
                        dut.ag_inst.layer_cnt,      // Layer hiện tại
                        dut.ag_inst.bf_pair_cnt,    // Số thứ tự cặp butterfly
                        
                        // Core 0 Addresses
                        dut.ag0_ra, dut.ag0_rb,
                        // Xác định Bank của Core 0 (Dựa trên bit cuối của địa chỉ A)
                        (dut.ag0_ra[0] == 0) ? "EVEN" : "ODD ",
                        
                        // Core 1 Addresses
                        dut.ag1_ra, dut.ag1_rb,
                        // Xác định Bank của Core 1
                        (dut.ag1_ra[0] == 0) ? "EVEN" : "ODD "
                    );
                end
            end
            $display("----------------------------------------------------------------------------------------------------------\n");
        end
    end

endmodule