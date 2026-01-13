module data_ram_128 (
    input  logic        clk,
    // Port A
    input  logic [6:0]  addr_a, // [LƯU Ý] Địa chỉ giảm còn 7 bit (0..127)
    input  logic signed [15:0] din_a,
    input  logic        we_a,
    output logic signed [15:0] dout_a,
    // Port B
    input  logic [6:0]  addr_b, // [LƯU Ý] Địa chỉ giảm còn 7 bit
    input  logic signed [15:0] din_b,
    input  logic        we_b,
    output logic signed [15:0] dout_b
);
    (* ramstyle = "M10K", no_rw_check *) logic signed [15:0] mem [0:127];

    always_ff @(posedge clk) begin
        if (we_a) mem[addr_a] <= din_a;
        else      dout_a <= mem[addr_a];
    end

    always_ff @(posedge clk) begin
        if (we_b) mem[addr_b] <= din_b;
        else      dout_b <= mem[addr_b];
    end
endmodule