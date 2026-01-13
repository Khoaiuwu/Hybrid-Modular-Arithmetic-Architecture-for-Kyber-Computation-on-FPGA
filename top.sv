module top (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start,
    input  logic        mode,      
    output logic        done,
    output logic        busy,
    
    // External Interface (Giao tiếp với RAM0)
    input  logic        ext_we,
    input  logic [7:0]  ext_addr,
    input  logic signed [15:0] ext_data_in,
    output logic signed [15:0] ext_data_out
);

    // =========================================================================
    // 1. SIGNAL DECLARATIONS
    // =========================================================================

    // --- Address Generator Outputs ---
    // Core 0 Addresses
    logic [7:0] ag0_ra, ag0_rb; // Read
    logic [7:0] ag0_wa, ag0_wb; // Write
    logic [6:0] rom0_addr;
    // Core 1 Addresses
    logic [7:0] ag1_ra, ag1_rb; // Read
    logic [7:0] ag1_wa, ag1_wb; // Write
    logic [6:0] rom1_addr;
    
    // Control Signals
    logic       gen_we, core_done, core_busy;
    logic       layer_lsb;     // 0: RAM0->RAM1, 1: RAM1->RAM0
    logic       is_scaling;    // Đang ở bước nhân hệ số
    logic       is_last_layer; // Báo hiệu layer cần truy cập chéo bank
    logic       system_active;
    logic       core_busy_latch;

    // --- Data Path Signals ---
    logic signed [15:0] c0_out1, c0_out2; // Core 0 Outputs
    logic signed [15:0] c1_out1, c1_out2; // Core 1 Outputs
    logic signed [15:0] w0, w1;           // Twiddle Factors

    // --- RAM Signals (4 RAMs) ---
    // Naming: r{BankID}{Parity}_{Signal}
    // r0e = RAM0 Even, r0o = RAM0 Odd
    // r1e = RAM1 Even, r1o = RAM1 Odd
    
    // RAM0 Even Bank
    logic [6:0]  r0e_aa, r0e_ab; logic [15:0] r0e_ia, r0e_ib; logic r0e_wa, r0e_wb;
    logic [15:0] r0e_da, r0e_db;
    // RAM0 Odd Bank
    logic [6:0]  r0o_aa, r0o_ab; logic [15:0] r0o_ia, r0o_ib; logic r0o_wa, r0o_wb;
    logic [15:0] r0o_da, r0o_db;
    
    // RAM1 Even Bank
    logic [6:0]  r1e_aa, r1e_ab; logic [15:0] r1e_ia, r1e_ib; logic r1e_wa, r1e_wb;
    logic [15:0] r1e_da, r1e_db;
    // RAM1 Odd Bank
    logic [6:0]  r1o_aa, r1o_ab; logic [15:0] r1o_ia, r1o_ib; logic r1o_wa, r1o_wb;
    logic [15:0] r1o_da, r1o_db;

    // =========================================================================
    // 2. INSTANCES: CONTROL & ROM
    // =========================================================================

    // Address Generator (Dual Core Version)
    address_generator ag_inst (
        .clk(clk), .rst_n(rst_n), .start(start), .mode(mode),
        // Core 0
        .addr0_a_read(ag0_ra), .addr0_b_read(ag0_rb),
        .addr0_a_write(ag0_wa), .addr0_b_write(ag0_wb),
        .rom0_addr(rom0_addr),
        // Core 1
        .addr1_a_read(ag1_ra), .addr1_b_read(ag1_rb),
        .addr1_a_write(ag1_wa), .addr1_b_write(ag1_wb),
        .rom1_addr(rom1_addr),
        // Control
        .we_write(gen_we), .done(core_done), .busy(core_busy),
        .layer_lsb(layer_lsb), .is_scaling(is_scaling), .is_last_layer(is_last_layer)
    );

    // Dual-Port ROM (Cấp W cho 2 Core)
    twiddle_rom rom_inst (
        .clk(clk), 
        .addr_a(rom0_addr), .data_out_a(w0),
        .addr_b(rom1_addr), .data_out_b(w1)
    );

    // Busy/Done Logic
    always_ff @(posedge clk or negedge rst_n) begin
        if(!rst_n) core_busy_latch <= 0;
        else if(start) core_busy_latch <= 1;
        else if(core_done) core_busy_latch <= 0;
    end
    assign system_active = core_busy_latch | gen_we;
    assign busy = system_active;
    assign done = core_done;

    // =========================================================================
    // 3. READ CROSSBAR (INPUT TO CORES)
    // =========================================================================
    logic signed [15:0] c0_in_a, c0_in_b, c1_in_a, c1_in_b;
    logic signed [15:0] bu0_in_b, bu1_in_b; // Inputs sau khi qua Scaling Mux
    logic signed [15:0] final_w0, final_w1;

    always_comb begin
        // Mặc định
        c0_in_a = 0; c0_in_b = 0; c1_in_a = 0; c1_in_b = 0;

        if (layer_lsb == 0) begin 
            // --- SOURCE IS RAM 0 ---
            if (!is_last_layer) begin
                // Normal Layer (Same Parity Access)
                // Core 0 cần 2 số Chẵn -> Lấy từ RAM0 Even (Port A & B)
                c0_in_a = r0e_da; c0_in_b = r0e_db;
                // Core 1 cần 2 số Lẻ  -> Lấy từ RAM0 Odd  (Port A & B)
                c1_in_a = r0o_da; c1_in_b = r0o_db;
            end else begin
                // Last/Scaling Layer (Mixed Parity Access)
                // Core 0: Lấy cặp (Chẵn, Lẻ) đầu tiên -> Port A của 2 Bank
                c0_in_a = r0e_da; c0_in_b = r0o_da;
                // Core 1: Lấy cặp (Chẵn, Lẻ) thứ hai -> Port B của 2 Bank
                c1_in_a = r0e_db; c1_in_b = r0o_db;
            end
        end else begin 
            // --- SOURCE IS RAM 1 ---
            if (!is_last_layer) begin
                c0_in_a = r1e_da; c0_in_b = r1e_db;
                c1_in_a = r1o_da; c1_in_b = r1o_db;
            end else begin
                c0_in_a = r1e_da; c0_in_b = r1o_da;
                c1_in_a = r1e_db; c1_in_b = r1o_db;
            end
        end
    end

    // --- SCALING MUX ---
    // Khi Scaling: Input B = 0, W = 3303 (1/256 mod Q)
    assign bu0_in_b = (is_scaling) ? 16'sd0 : c0_in_b;
    assign bu1_in_b = (is_scaling) ? 16'sd0 : c1_in_b;
    
    assign final_w0 = (is_scaling) ? 16'sd3303 : w0;
    assign final_w1 = (is_scaling) ? 16'sd3303 : w1;

    // =========================================================================
    // 4. CORE INSTANCES
    // =========================================================================
    butterfly_unit core0 (
        .clk(clk), .rst_n(rst_n), .mode(mode),
        .a_in(c0_in_a), .b_in(bu0_in_b), .w_in(final_w0),
        .out_1(c0_out1), .out_2(c0_out2)
    );
    
    butterfly_unit core1 (
        .clk(clk), .rst_n(rst_n), .mode(mode),
        .a_in(c1_in_a), .b_in(bu1_in_b), .w_in(final_w1),
        .out_1(c1_out1), .out_2(c1_out2)
    );

    // =========================================================================
    // 5. WRITE CROSSBAR & RAM CONTROL
    // =========================================================================
    
    // Logic ánh xạ Address vào RAM:
    // Physical Address = Logic Address [7:1] (Bỏ bit LSB do chia bank)
    
    always_comb begin
        // Reset toàn bộ tín hiệu điều khiển RAM về 0 để tránh latch
        r0e_wa=0; r0e_wb=0; r0o_wa=0; r0o_wb=0;
        r1e_wa=0; r1e_wb=0; r1o_wa=0; r1o_wb=0;
        r0e_aa=0; r0e_ab=0; r0o_aa=0; r0o_ab=0;
        r1e_aa=0; r1e_ab=0; r1o_aa=0; r1o_ab=0;
        r0e_ia=0; r0e_ib=0; r0o_ia=0; r0o_ib=0;
        r1e_ia=0; r1e_ib=0; r1o_ia=0; r1o_ib=0;

        if (!system_active) begin
            // -------------------------------------------------------------
            // EXTERNAL ACCESS MODE (Giao tiếp với RAM0)
            // -------------------------------------------------------------
            // Dựa vào bit LSB của ext_addr để chọn Bank
            if (ext_addr[0] == 0) begin
                // Ghi vào Even Bank
                r0e_wa = ext_we; 
                r0e_aa = ext_addr[7:1]; 
                r0e_ia = ext_data_in;
                // Cổng đọc cho external check
                r0e_ab = ext_addr[7:1]; 
            end else begin
                // Ghi vào Odd Bank
                r0o_wa = ext_we; 
                r0o_aa = ext_addr[7:1]; 
                r0o_ia = ext_data_in;
                // Cổng đọc
                r0o_ab = ext_addr[7:1];
            end
        end
        else begin
            // -------------------------------------------------------------
            // INTERNAL PROCESSING MODE
            // -------------------------------------------------------------
            
            // --- A. READ ADDRESS ASSIGNMENT ---
            // Gán địa chỉ đọc cho RAM (Source) dựa trên logic layer hiện tại
            if (!is_last_layer) begin
                // Normal: Core 0 đọc Even, Core 1 đọc Odd
                // Cả RAM Even và Odd đều phục vụ Port A cho Core tương ứng
                // (Set addr cho cả Port A và B vì logic đọc lấy cả 2)
                r0e_aa = ag0_ra[7:1]; r0e_ab = ag0_rb[7:1]; // Even RAM -> Core 0
                r1e_aa = ag0_ra[7:1]; r1e_ab = ag0_rb[7:1];
                
                r0o_aa = ag1_ra[7:1]; r0o_ab = ag1_rb[7:1]; // Odd RAM -> Core 1
                r1o_aa = ag1_ra[7:1]; r1o_ab = ag1_rb[7:1];
            end else begin
                // Last Layer: Core 0 đọc Port A, Core 1 đọc Port B (Của cả 2 RAM)
                r0e_aa = ag0_ra[7:1]; r0o_aa = ag0_rb[7:1]; // Port A -> Core 0
                r1e_aa = ag0_ra[7:1]; r1o_aa = ag0_rb[7:1];
                
                r0e_ab = ag1_ra[7:1]; r0o_ab = ag1_rb[7:1]; // Port B -> Core 1
                r1e_ab = ag1_ra[7:1]; r1o_ab = ag1_rb[7:1];
            end

            // --- B. WRITE LOGIC ---
            // Xác định RAM đích (Dest)
            if (layer_lsb == 1) begin 
                // === DESTINATION: RAM 0 ===
                if (!is_last_layer) begin
                     // Normal: Core 0 (Chẵn) -> Ghi RAM0 Even
                     r0e_wa = gen_we; r0e_wb = gen_we;
                     r0e_aa = ag0_wa[7:1]; r0e_ia = c0_out1; // Lưu ý: addr Write ghi đè addr Read (OK vì pipeline)
                     r0e_ab = ag0_wb[7:1]; r0e_ib = c0_out2;
                     
                     // Normal: Core 1 (Lẻ) -> Ghi RAM0 Odd
                     r0o_wa = gen_we; r0o_wb = gen_we;
                     r0o_aa = ag1_wa[7:1]; r0o_ia = c1_out1;
                     r0o_ab = ag1_wb[7:1]; r0o_ib = c1_out2;
                end else begin
                     // Last Layer: Output chéo
                     // Core 0 Out 1 (Chẵn) -> Even Port A
                     r0e_wa = gen_we; r0e_aa = ag0_wa[7:1]; r0e_ia = c0_out1;
                     // Core 0 Out 2 (Lẻ)   -> Odd Port A
                     r0o_wa = gen_we; r0o_aa = ag0_wb[7:1]; r0o_ia = c0_out2;
                     
                     // Core 1 Out 1 (Chẵn) -> Even Port B
                     r0e_wb = gen_we; r0e_ab = ag1_wa[7:1]; r0e_ib = c1_out1;
                     // Core 1 Out 2 (Lẻ)   -> Odd Port B
                     r0o_wb = gen_we; r0o_ab = ag1_wb[7:1]; r0o_ib = c1_out2;
                end
            end 
            else begin 
                // === DESTINATION: RAM 1 (Logic y hệt RAM 0) ===
                if (!is_last_layer) begin
                     r1e_wa = gen_we; r1e_wb = gen_we;
                     r1e_aa = ag0_wa[7:1]; r1e_ia = c0_out1;
                     r1e_ab = ag0_wb[7:1]; r1e_ib = c0_out2;
                     
                     r1o_wa = gen_we; r1o_wb = gen_we;
                     r1o_aa = ag1_wa[7:1]; r1o_ia = c1_out1;
                     r1o_ab = ag1_wb[7:1]; r1o_ib = c1_out2;
                end else begin
                     r1e_wa = gen_we; r1e_aa = ag0_wa[7:1]; r1e_ia = c0_out1;
                     r1o_wa = gen_we; r1o_aa = ag0_wb[7:1]; r1o_ia = c0_out2;
                     r1e_wb = gen_we; r1e_ab = ag1_wa[7:1]; r1e_ib = c1_out1;
                     r1o_wb = gen_we; r1o_ab = ag1_wb[7:1]; r1o_ib = c1_out2;
                end
            end
        end
    end

    // =========================================================================
    // 6. RAM INSTANTIATION (4 BANKS)
    // =========================================================================
    data_ram_128 ram0_even (
        .clk(clk),
        .addr_a(r0e_aa), .din_a(r0e_ia), .we_a(r0e_wa), .dout_a(r0e_da),
        .addr_b(r0e_ab), .din_b(r0e_ib), .we_b(r0e_wb), .dout_b(r0e_db)
    );
    data_ram_128 ram0_odd (
        .clk(clk),
        .addr_a(r0o_aa), .din_a(r0o_ia), .we_a(r0o_wa), .dout_a(r0o_da),
        .addr_b(r0o_ab), .din_b(r0o_ib), .we_b(r0o_wb), .dout_b(r0o_db)
    );

    data_ram_128 ram1_even (
        .clk(clk),
        .addr_a(r1e_aa), .din_a(r1e_ia), .we_a(r1e_wa), .dout_a(r1e_da),
        .addr_b(r1e_ab), .din_b(r1e_ib), .we_b(r1e_wb), .dout_b(r1e_db)
    );
    data_ram_128 ram1_odd (
        .clk(clk),
        .addr_a(r1o_aa), .din_a(r1o_ia), .we_a(r1o_wa), .dout_a(r1o_da),
        .addr_b(r1o_ab), .din_b(r1o_ib), .we_b(r1o_wb), .dout_b(r1o_db)
    );

    // =========================================================================
    // 7. EXTERNAL OUTPUT MUX
    // =========================================================================
    // Chọn đọc từ RAM0 Even hay Odd dựa trên bit LSB của addr
    // (Vì kết quả cuối cùng - sau Scaling - nằm ở RAM0)
    assign ext_data_out = (ext_addr[0] == 0) ? r0e_da : r0o_da;

endmodule