module ram #(parameter WORDS = 1048576) (
    input clk,
    input [19:0] dtn_addr,
    input [31:0] write_data,
    input write_enable,
    output reg [31:0] read_data
);

reg [31:0] mem [0:WORDS - 1];

// integer i;
// initial begin
//     for (i = 0; i < WORDS; i = i + 1)
//         mem[i] = 32'd0;
// end

always @(posedge clk) begin
    if (write_enable) begin
        mem[dtn_addr] <= write_data;
    end
    read_data <= mem[dtn_addr];
end

endmodule
