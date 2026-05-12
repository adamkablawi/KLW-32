module regfile (
    input clk,                  // Clock in
    input [3:0] dtn_reg,        // Destination register (to write)
    input [31:0] write_data,    // Data to be written
    input write_enable,         // Enabling write
    input [3:0] src_reg1,       // Source register 1 (like a)
    input [3:0] src_reg2,       // Source register 2 (like b)
    output wire [31:0] data_1,  // Data in the source register 1
    output wire [31:0] data_2   // Data in the source register 2
);

// Declaring 16 registers indexed 0-15 with each 32 bits held
reg [31:0] registers [0:15];   

// On first pass of module, all registers will contain 0
integer i;
initial begin
    for (i = 0; i < 16; i = i + 1)
        registers[i] = 32'd0;
end

// On end of clock cycle, writes data to destination if enabled
always @(posedge clk) begin
    if (write_enable) begin
        registers[dtn_reg] <= write_data;
    end
end

// Reads data from source registers
assign data_1 = registers[src_reg1];
assign data_2 = registers[src_reg2];

endmodule