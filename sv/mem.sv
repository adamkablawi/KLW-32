// KLW-32 hardware memory system
// 32 bit words, 20 bit word addresses (same address space as the emulator)
//
// Hardware memory map (RAM_AW = 12):
//   0x00000 - 0x00FFF  RAM    4K words (16 KB) of block RAM
//   0x01000 - 0xDFFFF  unmapped
//   0xE0000 - 0xEBFFF  VRAM   reserved for the VGA framebuffer (not built yet)
//   0xFFF00 - 0xFFFFF  MMIO   reserved (not built yet)
//
// Anything outside RAM reads as 0 and ignores writes. VRAM and MMIO keep the
// emulator's addresses so the same programs run on both.
//
// 4K x 32 uses 4 RAMB36 blocks, which fits every Spartan-7 part (XC7S6 has 5).

// Synchronous single-port block RAM, 2^AW words
module ram
  #(parameter AW = 12, DW = 32)
  (input logic clk, re, we,
   input logic [AW-1:0] addr,
   input logic [DW-1:0] dataIn,
   output logic [DW-1:0] dataOut);

    logic [DW-1:0] M [1 << AW];

    always_ff @(posedge clk) begin
        if (we) M[addr] <= dataIn;
        if (re) dataOut <= M[addr];
    end

endmodule: ram

// Address decoder between the CPU and the memory regions
module mem
  #(parameter RAM_AW = 12)
  (input logic clk, re, we,
   input logic [19:0] addr,
   input logic [31:0] dataIn,
   output logic [31:0] dataOut);

    logic ramSel, ramSel_q;
    logic [31:0] ramOut;

    assign ramSel = (addr[19:RAM_AW] == '0);

    ram #(.AW(RAM_AW)) u_ram (.clk, .re(re && ramSel), .we(we && ramSel),
                              .addr(addr[RAM_AW-1:0]), .dataIn,
                              .dataOut(ramOut));

    // Reads take a cycle, so remember which region the last read came from
    always_ff @(posedge clk)
        if (re) ramSel_q <= ramSel;

    assign dataOut = ramSel_q ? ramOut : '0;

endmodule: mem
