// Register implementation
// Parameterized reset value so the stack pointer can reset to the top of RAM
module register
  #(parameter WIDTH = 8, 
    parameter logic [WIDTH-1:0] RST_VAL = '0)
  (input logic [WIDTH-1:0] D,
   input logic clear, en, clk,
   output logic [WIDTH-1:0] Q);

    always_ff @(posedge clk, posedge clear) begin
        if (clear) Q <= RST_VAL;
        else if (en) Q <= D;
    end

endmodule: register

// 16 register regfile
// R0 not hardwired to 0 (programmer maintains this contract)
// R15 (SP) resets to SP_RST, the top of RAM; PUSH pre-decrements
module regfile
 #(parameter logic [31:0] SP_RST = 32'h01000)
 (input logic clk, we, rst,              // Clock, write enable, rst
  input logic [3:0] selRDS,              // Destination register (to write)
  input logic [31:0] in,                 // Data to be written
  input logic [3:0] selRS1, selRS2,      // Source register 1, 2
  output logic [31:0] dataRS1, dataRS2); // Data in the source register 1

    logic [15:0] load;
    logic [31:0] out [15:0];

    // 4 to 16 bit Decoder
    always_comb begin
        load = '0;
        if (we) begin
            load[selRDS] = 1'b1;
        end 
    end

    genvar i;
    generate
        for (i = 0; i < 16; i++) begin : rf
            register #(.WIDTH(32), .RST_VAL(i == 15 ? SP_RST : 32'h0))
                r (.D(in), .clk(clk), .en(load[i]), .clear(rst), .Q(out[i]));
        end
    endgenerate

    assign dataRS1 = out[selRS1];
    assign dataRS2 = out[selRS2];

endmodule: regfile