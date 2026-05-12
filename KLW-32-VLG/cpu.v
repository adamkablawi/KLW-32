module cpu (
    input clk,          // Must have clock
    input rst           // In case reset must happen
);

reg [19:0] pc;          // Program counter
reg [31:0] ir;          // Instruction register
reg [19:0] mar;         // Memory address register
reg [31:0] mbr;         // Memory buffer register
reg [3:0] flags;        // Stored flags (ZNCV)
reg [2:0] subcycle;     // Current subcycle out of 8
reg writes_reg;         // Determines whether writes are on
reg running;            // Is the damn thing on

wire [7:0] opcode = ir[31:24];                  // Operation code
wire [3:0] destination_register = ir[23:20];    // Destination register
wire [3:0] source_register = ir[19:16];         // Source register
wire [3:0] index_register = ir[15:12];          // Index Register
wire [4:0]  shamt  = ir[4:0];                   // Shift amount
wire [11:0] imm12  = ir[11:0];                  // 12 bit immediate
wire [19:0] addr20 = ir[19:0];                  // 20 bit address
wire [31:0] simm12 = {{20{imm12[11]}}, imm12};  // Sign extended immediate

reg [3:0]  rf_dtn_reg;          // Regfile destination register
reg [31:0] rf_write_data;       // Regfile data to be written
reg        rf_write_enable;     // Regfile write enable
reg [3:0]  rf_src_reg1;         // Regfile source register 1
reg [3:0]  rf_src_reg2;         // Regfile source register 2

wire [31:0] rf_data_1;          // Regfile data out 1
wire [31:0] rf_data_2;          // Regfile data out 2

reg [19:0] ram_dtn_addr;        // RAM destination address
reg [31:0] ram_write_data;      // RAM data to be written
reg ram_write_enable;           // RAM write enable
wire [31:0] ram_read_data;      // RAM data read

reg [3:0] alu_op;               // Current ALU operation
reg [31:0] alu_b;               // ALU secondary operand
wire [31:0] alu_res;            // ALU result
wire [3:0] alu_flags;           // ALU flags

// ===== Opcodes =====
// Single-cycle / no-operand
localparam OP_NOP      = 8'h00;
localparam OP_HLT      = 8'h01;

// Memory-operand arithmetic/logic: [op:8][rd:4][addr:20]
localparam OP_ADD      = 8'h02;
localparam OP_SUB      = 8'h03;
localparam OP_MUL      = 8'h04;
localparam OP_DIV      = 8'h05;
localparam OP_AND      = 8'h06;
localparam OP_IOR      = 8'h07;
localparam OP_XOR      = 8'h08;
localparam OP_CMP      = 8'h0D;

// Register-only (single register)
localparam OP_NOT      = 8'h09;
localparam OP_PUSH     = 8'h10;
localparam OP_POP      = 8'h11;

// Shifts: [op:8][rd:4][...:15][shamt:5]
localparam OP_SHL      = 8'h0A;
localparam OP_SHR      = 8'h0B;
localparam OP_ASR      = 8'h0C;

// Two-register
localparam OP_MOV      = 8'h0E;

// Load immediate: [op:8][rd:4][...:8][imm:12]
localparam OP_LDI      = 8'h0F;

// Register-register arithmetic/logic
localparam OP_ADD_REG  = 8'h20;
localparam OP_SUB_REG  = 8'h21;
localparam OP_MUL_REG  = 8'h22;
localparam OP_DIV_REG  = 8'h23;
localparam OP_AND_REG  = 8'h24;
localparam OP_IOR_REG  = 8'h25;
localparam OP_XOR_REG  = 8'h26;
localparam OP_CMP_REG  = 8'h27;

// Register-immediate arithmetic/compare
localparam OP_ADDI     = 8'h28;
localparam OP_SUBI     = 8'h29;
localparam OP_CMPI     = 8'h2A;

// Memory load/store
localparam OP_LDA      = 8'h80;
localparam OP_STA      = 8'h81;
localparam OP_LDX      = 8'h30;  // Rd = RAM[Rb + Ri]
localparam OP_STX      = 8'h31;  // RAM[Rb + Ri] = Rs

// Control flow
localparam OP_JMP      = 8'hC0;
localparam OP_JEQ      = 8'hC1;
localparam OP_JNE      = 8'hC2;
localparam OP_JLT      = 8'hC3;
localparam OP_JGE      = 8'hC4;
localparam OP_CALL     = 8'hC5;
localparam OP_RET      = 8'hC6;

// Flags
localparam FLAG_Z = 0;
localparam FLAG_N = 1;
localparam FLAG_C = 2;
localparam FLAG_V = 3;

// ALU opcodes
localparam ALU_ADD = 4'h0;
localparam ALU_SUB = 4'h1;
localparam ALU_MUL = 4'h2;
localparam ALU_DIV = 4'h3;
localparam ALU_AND = 4'h4;
localparam ALU_IOR = 4'h5;
localparam ALU_XOR = 4'h6;
localparam ALU_NOT = 4'h7;
localparam ALU_SHL = 4'h8;
localparam ALU_SHR = 4'h9;
localparam ALU_ASR = 4'hA;

regfile register_file (
    .clk(clk),    
    .dtn_reg(rf_dtn_reg),       
    .write_data(rf_write_data),  
    .write_enable(rf_write_enable),     
    .src_reg1(rf_src_reg1),      
    .src_reg2(rf_src_reg2),    
    .data_1(rf_data_1), 
    .data_2(rf_data_2)  
);

ram random_access_memory (
    .clk(clk),
    .dtn_addr(ram_dtn_addr),
    .write_data(ram_write_data),
    .write_enable(ram_write_enable),
    .read_data(ram_read_data)
);

alu arithmetic_logic_unit(
    .a(rf_data_1),
    .b(alu_b),
    .op(alu_op),
    .res(alu_res),
    .flags(alu_flags)
);


/*
State Machine Description:

    cycle 0: ram_dtn_addr <= mar          (always)
    cycle 1: pc <= pc + 1                 (always)
    cycle 2: mbr <= ram[ram_dtn_addr]     (always)
    cycle 3: ir <= mbr                    (always)
    cycle 4: decode — set up regfile reads and alu_op (depends on opcode)
    cycle 5: wait for memory read in flight (no-op for non-memory ops)
    cycle 6: latch ALU operand b (from RAM or rf_data_2)
    cycle 7: writeback + mar <= pc

*/

always @(posedge clk) begin
    if (rst) begin
        pc               <= 0;
        mar              <= 0;
        ir               <= 0;
        mbr              <= 0;
        flags            <= 0;
        subcycle         <= 0;
        running          <= 1;
        writes_reg       <= 0;
        rf_write_enable  <= 0;
        ram_write_enable <= 0;
    end else if (running) begin
        subcycle <= (subcycle >= 3'd7) ? 3'd0 : subcycle + 1;
        rf_write_enable  <= 0;
        ram_write_enable <= 0;
        case (subcycle)
            3'd0: ram_dtn_addr <= mar;
            3'd1: pc <= pc + 1;
            3'd2: mbr <= ram_read_data;
            3'd3: ir <= mbr;

            // Cycle 4: latch read addresses, ALU op, and anything available from IR
            3'd4: begin
                case (opcode)
                    OP_ADD, OP_SUB, OP_MUL, OP_DIV,
                    OP_AND, OP_IOR, OP_XOR, OP_CMP: begin
                        rf_src_reg1  <= destination_register;
                        ram_dtn_addr <= addr20;
                        writes_reg   <= (opcode != OP_CMP);
                    end
                    OP_ADD_REG, OP_SUB_REG, OP_MUL_REG,
                    OP_DIV_REG, OP_AND_REG, OP_IOR_REG,
                    OP_XOR_REG, OP_CMP_REG: begin
                        rf_src_reg1  <= destination_register;
                        rf_src_reg2  <= source_register;
                        writes_reg   <= (opcode != OP_CMP_REG);
                    end
                    OP_ADDI, OP_SUBI, OP_CMPI: begin
                        rf_src_reg1  <= destination_register;
                        alu_b        <= simm12;       // immediate is available now
                        writes_reg   <= (opcode != OP_CMPI);
                    end
                    OP_NOT, OP_SHL, OP_SHR, OP_ASR: begin
                        rf_src_reg1  <= destination_register;
                        alu_b        <= shamt;        // shamt is available now
                        writes_reg   <= 1;
                    end
                    OP_MOV: begin
                        rf_src_reg1  <= source_register;
                        alu_b        <= 32'd0;        // MOV = src | 0
                        writes_reg   <= 1;
                    end
                    OP_LDI: begin
                        // No ALU, no regfile read needed — write directly
                        rf_dtn_reg      <= destination_register;
                        rf_write_data   <= simm12;
                        rf_write_enable <= 1;
                        flags           <= {1'b0, 1'b0, simm12[31], (simm12 == 32'd0)};
                    end
                    OP_LDA: begin
                        ram_dtn_addr <= addr20;
                        writes_reg   <= 1;
                    end
                    OP_STA: begin
                        rf_src_reg1  <= destination_register;   // value to store
                        ram_dtn_addr <= addr20;            // destination
                    end
                    OP_HLT: running <= 0;
                    OP_NOP: begin end
                    default: begin end
                endcase

                case (opcode)
                    OP_ADD, OP_ADD_REG, OP_ADDI:           alu_op <= ALU_ADD;
                    OP_SUB, OP_SUB_REG, OP_SUBI,
                    OP_CMP, OP_CMP_REG, OP_CMPI:           alu_op <= ALU_SUB;
                    OP_MUL, OP_MUL_REG:                    alu_op <= ALU_MUL;
                    OP_DIV, OP_DIV_REG:                    alu_op <= ALU_DIV;
                    OP_AND, OP_AND_REG:                    alu_op <= ALU_AND;
                    OP_IOR, OP_IOR_REG, OP_MOV:            alu_op <= ALU_IOR;
                    OP_XOR, OP_XOR_REG:                    alu_op <= ALU_XOR;
                    OP_NOT:                                alu_op <= ALU_NOT;
                    OP_SHL:                                alu_op <= ALU_SHL;
                    OP_SHR:                                alu_op <= ALU_SHR;
                    OP_ASR:                                alu_op <= ALU_ASR;
                    default: begin end
                endcase
            end
            // Cycle 5: rf_data_* are now valid. ram_read_data is NOT yet
            // valid for an address set in C4 (RAM is sync, 1-cycle latency).
            3'd5: begin
                case (opcode)
                    OP_ADD_REG, OP_SUB_REG, OP_MUL_REG,
                    OP_DIV_REG, OP_AND_REG, OP_IOR_REG,
                    OP_XOR_REG, OP_CMP_REG: begin
                        alu_b <= rf_data_2;
                    end
                    OP_STA: begin
                        ram_write_data   <= rf_data_1;
                        ram_write_enable <= 1;
                    end
                    default: begin end
                endcase
            end

            // Cycle 6: ram_read_data is now valid. Latch alu_b for mem-ALU ops,
            // and do LDA writeback. For reg-reg / immediate / shift / MOV,
            // alu_res is already valid (alu_b was latched in C4 or C5) — write back.
            3'd6: begin
                case (opcode)
                    OP_ADD, OP_SUB, OP_MUL, OP_DIV,
                    OP_AND, OP_IOR, OP_XOR, OP_CMP: begin
                        alu_b <= ram_read_data;
                    end
                    OP_ADD_REG, OP_SUB_REG, OP_MUL_REG,
                    OP_DIV_REG, OP_AND_REG, OP_IOR_REG,
                    OP_XOR_REG, OP_CMP_REG,
                    OP_ADDI, OP_SUBI, OP_CMPI,
                    OP_NOT, OP_SHL, OP_SHR, OP_ASR,
                    OP_MOV: begin
                        rf_dtn_reg      <= destination_register;
                        rf_write_data   <= alu_res;
                        rf_write_enable <= writes_reg;
                        flags           <= alu_flags;
                    end
                    OP_LDA: begin
                        rf_dtn_reg      <= destination_register;
                        rf_write_data   <= ram_read_data;
                        rf_write_enable <= writes_reg;
                    end
                    default: begin end
                endcase
            end

            // Cycle 7: writeback for mem-ALU ops (alu_b was latched in C6, alu_res now valid).
            3'd7: begin
                case (opcode)
                    OP_ADD, OP_SUB, OP_MUL, OP_DIV,
                    OP_AND, OP_IOR, OP_XOR, OP_CMP: begin
                        rf_dtn_reg      <= destination_register;
                        rf_write_data   <= alu_res;
                        rf_write_enable <= writes_reg;
                        flags           <= alu_flags;
                    end
                    default: begin end
                endcase
                mar <= pc;
            end
        endcase
    end
end

endmodule