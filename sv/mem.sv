// Synchronous read/write memory
// 32 bit wordsize, 20 bit addressing

module mem
  #(parameter AW = 20, DW = 32)
  (input logic re, we, clk,
   input logic [AW-1:0] addr,
   input logic [DW-1:0] dataIn,
   output logic [DW-1:0] dataOut);

    logic [DW-1:0] M [1 << AW];

    always_ff @(posedge clk) begin
        if (we) M[addr] <= dataIn;
        if (re) dataOut <= M[addr];
    end

endmodule: mem