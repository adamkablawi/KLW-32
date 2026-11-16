module datapath
 #(parameter RAM_AW = 12)      // RAM is 2^RAM_AW words; see mem.sv for the map
 (input logic clk, rst,
  // load enables
  input logic pcLd, marLd, irLd, flgLd, regWE,
  input logic memRE, memWE,
  // mux selects
  input logic [1:0] rs1Sel,    // 0: rd   1: rs/rb   2: SP
  input logic rs2Sel,          // 0: rs   1: ri
  input logic [2:0] aluSrcB,   // 0: rs2  1: mem  2: imm32  3: shamt  4: const 1
  input logic [3:0] aluOp,
  input logic rfDstSel,        // 0: rd   1: SP
  input logic rfWrSel,         // 0: ALU  1: mem
  input logic memDinSel,       // 0: rs1 data  1: PC
  input logic [1:0] pcSrc,     // 0: PC+1  1: addr20  2: mem
  input logic [2:0] marSrc,    // 0: PC 1: addr20 2: ALU 3: rs1 data 4: next PC
  // to control
  output logic [7:0] opcode,
  output logic [3:0] flags,
  output logic divZero);

    logic [19:0] pc_q, mar_q, pc_d, mar_d;
    logic [31:0] ir_q;
    logic [31:0] dataRS1, dataRS2, aluB, aluOut, rfIn, memIn, memOut;
    logic [3:0] rd, rs, ri, selRS1, selRS2, selRD, aluFlg;
    logic [19:0] addr20;
    logic [31:0] imm32;
    logic [4:0] shamt;

    // IR fields
    assign opcode = ir_q[31:24];
    assign rd = ir_q[23:20];
    assign rs = ir_q[19:16];   // also rb for LDX/STX
    assign ri = ir_q[15:12];
    assign addr20 = ir_q[19:0];
    assign imm32 = {{20{ir_q[11]}}, ir_q[11:0]};
    assign shamt = ir_q[4:0];

    // muxes
    always_comb begin
        unique case (rs1Sel)
            2'd0: selRS1 = rd;
            2'd1: selRS1 = rs;
            2'd2: selRS1 = 4'd15;
            default: selRS1 = rd;
        endcase

        selRS2 = rs2Sel ? ri : rs;
        selRD = rfDstSel ? 4'd15 : rd;

        unique case (aluSrcB)
            3'd0: aluB = dataRS2;
            3'd1: aluB = memOut;
            3'd2: aluB = imm32;
            3'd3: aluB = {27'b0, shamt};
            3'd4: aluB = 32'd1;
            default: aluB = dataRS2;
        endcase

        unique case (rfWrSel)
            2'd0: rfIn = aluOut;
            2'd1: rfIn = memOut;
            default: rfIn = aluOut;
        endcase

        memIn = memDinSel ? {12'b0, pc_q} : dataRS1;

        unique case (pcSrc)
            2'd0: pc_d = pc_q + 20'd1;
            2'd1: pc_d = addr20;
            2'd2: pc_d = memOut[19:0];
            default: pc_d = pc_q + 20'd1;
        endcase

        unique case (marSrc)
            3'd0: mar_d = pc_q;
            3'd1: mar_d = addr20;
            3'd2: mar_d = aluOut[19:0];
            3'd3: mar_d = dataRS1[19:0];   // POP, RET: old SP
            3'd4: mar_d = pc_d;            // RET: new PC
            default: mar_d = pc_q;
        endcase
    end

    regfile #(.SP_RST(1 << RAM_AW)) rf (.clk, .we(regWE), .rst,
                .selRDS(selRD), .in(rfIn), .selRS1, .selRS2,
                .dataRS1, .dataRS2);

    alu u_alu (.a(dataRS1), .b(aluB), .op(aluOp),
               .res(aluOut), .flags(aluFlg), .divZero(divZero));

    register #(4) flgReg (.clk, .D(aluFlg), .clear(rst), .en(flgLd), .Q(flags));
    register #(20) pcReg (.clk, .D(pc_d), .clear(rst), .en(pcLd), .Q(pc_q));
    register #(20) marReg (.clk, .D(mar_d), .clear(rst), .en(marLd), .Q(mar_q));
    register #(32) irReg (.clk, .D(memOut), .clear(rst), .en(irLd), .Q(ir_q));

    mem #(.RAM_AW(RAM_AW)) u_mem (.clk(clk), .re(memRE), .we(memWE), .addr(mar_q),
                                  .dataIn(memIn), .dataOut(memOut));

endmodule: datapath

module fsm
 (input logic clk, rst,
  input logic [7:0] opcode,
  input logic [3:0] flags,
  input logic divZero,
  output logic pcLd, marLd, irLd, flgLd, regWE, memRE, memWE,
  output logic rs2Sel, rfDstSel, rfWrSel, memDinSel,
  output logic [1:0] rs1Sel, pcSrc,
  output logic [2:0] aluSrcB, marSrc,
  output logic [3:0] aluOp,
  output logic halt);

    enum logic [3:0] {S0, S1, S2, S3, S4, S5, S6, S7, HLT} ns, cs;

    typedef enum logic [7:0] {
        OP_NOP = 8'h00, OP_HLT = 8'h01, OP_ADD = 8'h02, OP_SUB = 8'h03,
        OP_MUL = 8'h04, OP_DIV = 8'h05, OP_AND = 8'h06, OP_IOR = 8'h07,
        OP_XOR = 8'h08, OP_NOT = 8'h09, OP_SHL = 8'h0A, OP_SHR = 8'h0B,
        OP_ASR = 8'h0C, OP_CMP = 8'h0D, OP_MOV = 8'h0E, OP_LDI = 8'h0F,
        OP_PUSH = 8'h10, OP_POP = 8'h11,
        OP_ADD_REG = 8'h20, OP_SUB_REG = 8'h21, OP_MUL_REG = 8'h22, OP_DIV_REG = 8'h23,
        OP_AND_REG = 8'h24, OP_IOR_REG = 8'h25, OP_XOR_REG = 8'h26, OP_CMP_REG = 8'h27,
        OP_ADDI = 8'h28, OP_SUBI = 8'h29, OP_CMPI = 8'h2A,
        OP_LDX = 8'h30, OP_STX = 8'h31,
        OP_LDA = 8'h80, OP_STA = 8'h81,
        OP_JMP = 8'hC0, OP_JEQ = 8'hC1, OP_JNE = 8'hC2, OP_JLT = 8'hC3,
        OP_JGE = 8'hC4, OP_CALL = 8'hC5, OP_RET = 8'hC6
    } opcode_t;

    // ALU op encodings (must match the alu enum)
    typedef enum logic [3:0] {A_ADD = 4'h0, A_SUB = 4'h1, A_NOT = 4'h7,
        A_SHL = 4'h8, A_SHR = 4'h9, A_ASR = 4'hA, A_PASSB = 4'hB} alu_op_t;

    always_ff @(posedge clk, posedge rst) begin
        if (rst) cs <= S0;
        else cs <= ns;
    end

    // Next state logic
    always_comb begin
        unique case (cs)
            S0: ns = S1;
            S1: ns = S2;
            S2: ns = S3;
            S3: ns = S4;
            S4: ns = S5;
            S5: begin
                if (halt) ns = HLT;
                else ns = S6;
            end
            S6: ns = S7;
            S7: ns = S0;
            HLT: ns = HLT;
            default: ns = S0;
        endcase
    end

    // Branch condition, flags = {V, C, N, Z}
    logic take;
    always_comb begin
        unique case (opcode)
            OP_JEQ: take = flags[0];
            OP_JNE: take = !flags[0];
            OP_JLT: take = flags[1] ^ flags[3];
            OP_JGE: take = !(flags[1] ^ flags[3]);
            default: take = 1'b0;
        endcase
    end

    // Output logic
    always_comb begin
        pcLd = 1'b0; marLd = 1'b0; irLd = 1'b0; flgLd = 1'b0;
        regWE = 1'b0; memRE = 1'b0; memWE = 1'b0;
        rs2Sel = 1'b0; rfDstSel = 1'b0; rfWrSel = 1'b0; memDinSel = 1'b0;
        rs1Sel = 2'd0; pcSrc = 2'd0; aluSrcB = 3'd0; marSrc = 3'd0;
        aluOp = A_ADD; halt = 1'b0;

        unique case (cs)
            S1: pcLd = 1'b1;
            S3: memRE = 1'b1;
            S4: irLd = 1'b1;
            S5: unique case (opcode)
                OP_ADD_REG, OP_SUB_REG, OP_MUL_REG, OP_DIV_REG,
                OP_AND_REG, OP_IOR_REG, OP_XOR_REG: begin
                    aluOp = opcode[3:0]; 
                    regWE = !divZero; flgLd = 1'b1;
                end
                OP_CMP_REG: begin aluOp = A_SUB; flgLd = 1'b1; end
                OP_ADDI: begin aluSrcB = 3'd2; aluOp = A_ADD; regWE = 1'b1; flgLd = 1'b1; end
                OP_SUBI: begin aluSrcB = 3'd2; aluOp = A_SUB; regWE = 1'b1; flgLd = 1'b1; end
                OP_CMPI: begin aluSrcB = 3'd2; aluOp = A_SUB; flgLd = 1'b1; end
                OP_NOT: begin aluOp = A_NOT; regWE = 1'b1; flgLd = 1'b1; end
                OP_SHL: begin aluSrcB = 3'd3; aluOp = A_SHL; regWE = 1'b1; flgLd = 1'b1; end
                OP_SHR: begin aluSrcB = 3'd3; aluOp = A_SHR; regWE = 1'b1; flgLd = 1'b1; end
                OP_ASR: begin aluSrcB = 3'd3; aluOp = A_ASR; regWE = 1'b1; flgLd = 1'b1; end
                OP_MOV: begin aluOp = A_PASSB; regWE = 1'b1; flgLd = 1'b1; end
                OP_LDI: begin aluSrcB = 3'd2; aluOp = A_PASSB; regWE = 1'b1; flgLd = 1'b1; end

                // memory operand: MAR <- addr20
                OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_AND, OP_IOR, OP_XOR,
                OP_CMP, OP_LDA, OP_STA: begin marLd = 1'b1; marSrc = 3'd1; end

                // indexed: MAR <- Rb + Ri (no flags)
                OP_LDX, OP_STX: begin
                    rs1Sel = 2'd1; rs2Sel = 1'b1; aluOp = A_ADD;
                    marLd = 1'b1; marSrc = 3'd2;
                end

                // SP <- SP - 1, MAR <- SP - 1
                OP_PUSH, OP_CALL: begin
                    rs1Sel = 2'd2; aluSrcB = 3'd4; aluOp = A_SUB;
                    rfDstSel = 1'b1; regWE = 1'b1; marLd = 1'b1; marSrc = 3'd2;
                end

                // MAR <- SP, SP <- SP + 1
                OP_POP, OP_RET: begin
                    rs1Sel = 2'd2; aluSrcB = 3'd4; aluOp = A_ADD;
                    rfDstSel = 1'b1; regWE = 1'b1; marLd = 1'b1; marSrc = 3'd3;
                end

                // valid opcodes with nothing to do in S5
                OP_NOP, OP_JMP, OP_JEQ, OP_JNE, OP_JLT, OP_JGE: ;

                OP_HLT: halt = 1'b1;
                default: halt = 1'b1;
            endcase
            S6: unique case (opcode)
                OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_AND, OP_IOR, OP_XOR,
                OP_CMP, OP_LDA, OP_LDX, OP_POP, OP_RET: memRE = 1'b1;
                OP_STA, OP_STX, OP_PUSH:                memWE = 1'b1;
                OP_CALL: begin memWE = 1'b1; memDinSel = 1'b1; end
                default: ;
            endcase
            S7: begin
                marLd = 1'b1;
                unique case (opcode)
                    OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_AND, OP_IOR, OP_XOR: begin
                        aluSrcB = 3'd1; aluOp = opcode[3:0] - 4'd2;
                        regWE = !divZero; flgLd = 1'b1;
                    end
                    OP_CMP: begin aluSrcB = 3'd1; aluOp = A_SUB; flgLd = 1'b1; end
                    OP_LDA, OP_LDX, OP_POP: begin rfWrSel = 1'b1; regWE = 1'b1; end
                    OP_JMP, OP_CALL: begin pcLd = 1'b1; pcSrc = 2'd1; marSrc = 3'd4; end
                    OP_JEQ, OP_JNE, OP_JLT, OP_JGE:
                        if (take) begin pcLd = 1'b1; pcSrc = 2'd1; marSrc = 3'd4; end
                    OP_RET: begin pcLd = 1'b1; pcSrc = 2'd2; marSrc = 3'd4; end
                    default: ;
                endcase
            end
            HLT: halt = 1'b1;
            default: ; // S0 and S2
        endcase
    end

endmodule: fsm

module cpu
 #(parameter RAM_AW = 12)      // 4K words of RAM
 (input logic clk, rst,
  output logic halt);

    logic pcLd, marLd, irLd, flgLd, regWE, memRE, memWE;
    logic rs2Sel, rfDstSel, rfWrSel, memDinSel, divZero;
    logic [1:0] rs1Sel, pcSrc;
    logic [2:0] aluSrcB, marSrc;
    logic [3:0] aluOp, flags;
    logic [7:0] opcode;

    datapath #(.RAM_AW(RAM_AW)) dp (.*);
    fsm ctl (.*);

endmodule: cpu