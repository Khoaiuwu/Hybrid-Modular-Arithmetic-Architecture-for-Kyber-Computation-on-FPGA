module twiddle_rom (
    input  logic        clk,
    input  logic [6:0]  addr_a, // Cho Core 0
    output logic signed [15:0] data_out_a,
    
    input  logic [6:0]  addr_b, // Cho Core 1 [NEW]
    output logic signed [15:0] data_out_b  // [NEW]
);
    (* ramstyle = "M10K" *) logic signed [15:0] rom [0:127];

    initial begin
        $readmemh("rom_data.txt", rom);
    end

    always_ff @(posedge clk) begin
        data_out_a <= rom[addr_a];
        data_out_b <= rom[addr_b]; // Cổng đọc thứ 2
    end
endmodule