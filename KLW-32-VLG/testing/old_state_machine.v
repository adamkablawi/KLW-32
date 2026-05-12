
if (running) begin
        subcycle <= (subcycle >= 3'd7) ? 3'd0 : subcycle + 1;
        rf_write_enable  <= 0;
        ram_write_enable <= 0;
        case (subcycle)
            3'd0: ram_dtn_addr <= mar;
            3'd1: pc <= pc + 1;
            3'd2: mbr <= ram_read_data;
            3'd3: ir <= mbr;

            // Cycle 4: load the decoded registers into necessary places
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
                        writes_reg   <= (opcode != OP_CMPI);
                    end
                    OP_NOT, OP_SHL, OP_SHR, OP_ASR: begin
                        rf_src_reg1  <= destination_register;
                        writes_reg   <= 1;
                    end
                    OP_MOV: begin
                        rf_src_reg1  <= source_register;
                        writes_reg   <= 1;
                    end
                    OP_LDI: begin
                        rf_src_reg1  <= destination_register;
                        writes_reg   <= 1;
                    end
                    OP_LDA: begin
                        ram_dtn_addr <= addr20;
                        writes_reg   <= 1;
                    end
                    OP_HLT: running <= 0;
                    OP_NOP: begin end
                    default: begin end
                endcase
                
                // Separate case for alu_op since it differs per opcode
                case (opcode)
                    OP_ADD: alu_op <= ALU_ADD;
                    OP_SUB: alu_op <= ALU_SUB;
                    OP_MUL: alu_op <= ALU_MUL;
                    OP_DIV: alu_op <= ALU_DIV;
                    OP_AND: alu_op <= ALU_AND;
                    OP_IOR: alu_op <= ALU_IOR;
                    OP_XOR: alu_op <= ALU_XOR;
                    OP_CMP: alu_op <= ALU_SUB;
                    OP_ADD_REG: alu_op <= ALU_ADD;
                    OP_SUB_REG: alu_op <= ALU_SUB;
                    OP_MUL_REG: alu_op <= ALU_MUL;
                    OP_DIV_REG: alu_op <= ALU_DIV;
                    OP_AND_REG: alu_op <= ALU_AND;
                    OP_IOR_REG: alu_op <= ALU_IOR;
                    OP_XOR_REG: alu_op <= ALU_XOR;
                    OP_CMP_REG: alu_op <= ALU_SUB;
                    OP_ADDI: alu_op <= ALU_ADD;
                    OP_SUBI: alu_op <= ALU_SUB;
                    OP_CMPI: alu_op <= ALU_SUB;
                    OP_NOT: alu_op <= ALU_NOT;
                    OP_SHL: alu_op <= ALU_SHL;
                    OP_SHR: alu_op <= ALU_SHR;
                    OP_ASR: alu_op <= ALU_ASR;
                    OP_MOV: alu_op <= ALU_IOR; 
                    OP_NOP, OP_LDI, OP_HLT, OP_LDA: begin end
                    default: begin end
                endcase
            end

            3'd5: begin 
                case (opcode)
                    OP_ADD, OP_SUB, OP_MUL, OP_DIV,
                    OP_AND, OP_IOR, OP_XOR, OP_CMP,
                    OP_ADD_REG, OP_SUB_REG, OP_MUL_REG, 
                    OP_DIV_REG, OP_AND_REG, OP_IOR_REG, 
                    OP_XOR_REG, OP_CMP_REG,
                    OP_ADDI, OP_SUBI, OP_CMPI,
                    OP_NOT, OP_SHL, OP_SHR, OP_ASR,
                    OP_MOV, OP_LDI, OP_NOP, OP_HLT,
                    OP_LDA: begin end
                    default: begin end
                endcase
            end  

            3'd6: begin 
                case (opcode)
                    OP_ADD, OP_SUB, OP_MUL, OP_DIV,
                    OP_AND, OP_IOR, OP_XOR, OP_CMP: begin
                        alu_b <= ram_read_data;
                    end
                    OP_ADD_REG, OP_SUB_REG, OP_MUL_REG, 
                    OP_DIV_REG, OP_AND_REG, OP_IOR_REG, 
                    OP_XOR_REG, OP_CMP_REG: begin 
                        alu_b <= rf_data_2;
                    end
                    OP_ADDI, OP_SUBI, OP_CMPI: begin
                        alu_b <= simm12;
                    end
                    OP_NOT, OP_SHL, OP_SHR, OP_ASR: begin
                        alu_b <= shamt;
                    end
                    OP_LDA: begin
                        rf_dtn_reg      <= destination_register;
                        rf_write_data   <= ram_read_data;   // latch here, same as mem-ALU ops
                    end
                    OP_MOV: alu_b <= 32'd0;
                    OP_NOP, OP_HLT, OP_LDI: begin end
                    default: begin end
                endcase
            end

            3'd7: begin
                case (opcode)
                    OP_ADD, OP_SUB, OP_MUL, OP_DIV,
                    OP_AND, OP_IOR, OP_XOR, OP_CMP,
                    OP_ADD_REG, OP_SUB_REG, OP_MUL_REG, 
                    OP_DIV_REG, OP_AND_REG, OP_IOR_REG, 
                    OP_XOR_REG, OP_CMP_REG, OP_ADDI, 
                    OP_SUBI, OP_CMPI, OP_NOT, OP_SHL,
                    OP_SHR, OP_ASR, OP_MOV: begin
                        rf_dtn_reg <= destination_register;          // Regfile destination register
                        rf_write_data <= alu_res;       // Regfile data to be written
                        rf_write_enable <= writes_reg;  // Regfile write enable
                        flags <= alu_flags;
                    end
                    OP_LDA: begin
                        rf_write_enable <= writes_reg; 
                    end
                    OP_LDI: begin
                        rf_dtn_reg      <= destination_register;
                        rf_write_data   <= simm12;
                        rf_write_enable <= writes_reg;
                        flags           <= {1'b0,                      // V = 0
                                            1'b0,                      // C = 0
                                            simm12[31],                // N
                                            (simm12 == 32'd0)};        // Z
                    end
                    OP_NOP, OP_HLT: begin end
                    default: begin end
                endcase
                mar <= pc;
            end
        endcase
    end