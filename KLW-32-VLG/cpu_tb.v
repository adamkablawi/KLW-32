`timescale 1ns/1ps

module cpu_tb;

    reg clk;
    reg rst;
    integer i;

    cpu dut (
        .clk(clk),
        .rst(rst)
    );

    // =========================================================
    // Clock
    // =========================================================

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // =========================================================
    // Helpers
    // =========================================================

    task reset_cpu;
    begin
        rst = 1;
        #20;
        rst = 0;
    end
    endtask

    // One full instruction = 8 cycles
    task wait_instruction;
    begin
        #100;
    end
    endtask

    // =========================================================
    // Opcode constants
    // =========================================================

    localparam OP_LDA = 8'h80;

    // =========================================================
    // Test sequence
    // =========================================================

    initial begin

        // =====================================================
        // INITIALIZE WHOLE MEMORY
        // =====================================================

        

        for (i = 0; i < 256; i = i + 1)
            dut.random_access_memory.mem[i] = 32'h00000000;

        // =====================================================
        // RESET
        // =====================================================

        reset_cpu();

        // =====================================================
        // TEST 1
        // BASIC LDA
        // R1 <- MEM[16]
        // =====================================================

        dut.random_access_memory.mem[0]  = 32'h80100010;
        dut.random_access_memory.mem[16] = 32'hDEADBEEF;

        wait_instruction();

        if (dut.register_file.registers[1] === 32'hDEADBEEF)
            $display("TEST1 BASIC LDA PASS");
        else begin
            $display("TEST1 BASIC LDA FAIL");
            $display("Expected: DEADBEEF");
            $display("Got     : %h",
                dut.register_file.registers[1]);
        end

        // =====================================================
        // TEST 2
        // LOAD ZERO
        // =====================================================

        reset_cpu();

        dut.random_access_memory.mem[0]  = 32'h80200020;
        dut.random_access_memory.mem[32] = 32'h00000000;

        wait_instruction();

        if (dut.register_file.registers[2] === 32'h00000000)
            $display("TEST2 LOAD ZERO PASS");
        else begin
            $display("TEST2 LOAD ZERO FAIL");
            $display("Expected: 00000000");
            $display("Got     : %h",
                dut.register_file.registers[2]);
        end

        // =====================================================
        // TEST 3
        // LOAD ALL ONES
        // =====================================================

        reset_cpu();

        dut.random_access_memory.mem[0]  = 32'h80300030;
        dut.random_access_memory.mem[48] = 32'hFFFFFFFF;

        wait_instruction();

        if (dut.register_file.registers[3] === 32'hFFFFFFFF)
            $display("TEST3 LOAD FFFFFFFF PASS");
        else begin
            $display("TEST3 LOAD FFFFFFFF FAIL");
            $display("Expected: FFFFFFFF");
            $display("Got     : %h",
                dut.register_file.registers[3]);
        end

        // =====================================================
        // TEST 4
        // LOAD HIGH BIT SET
        // =====================================================

        reset_cpu();

        dut.random_access_memory.mem[0]  = 32'h80400040;
        dut.random_access_memory.mem[64] = 32'h80000000;

        wait_instruction();

        if (dut.register_file.registers[4] === 32'h80000000)
            $display("TEST4 LOAD NEGATIVE BIT PASS");
        else begin
            $display("TEST4 LOAD NEGATIVE BIT FAIL");
            $display("Expected: 80000000");
            $display("Got     : %h",
                dut.register_file.registers[4]);
        end

        // =====================================================
        // TEST 5
        // MULTIPLE SEQUENTIAL LDA INSTRUCTIONS
        // =====================================================

        reset_cpu();

        // Instruction stream
        dut.random_access_memory.mem[0] = 32'h80500050; // LDA R5,[80]
        dut.random_access_memory.mem[1] = 32'h80600060; // LDA R6,[96]
        dut.random_access_memory.mem[2] = 32'h80700070; // LDA R7,[112]

        // Data
        dut.random_access_memory.mem[80]  = 32'h11111111;
        dut.random_access_memory.mem[96]  = 32'h22222222;
        dut.random_access_memory.mem[112] = 32'h33333333;

        wait_instruction();
        wait_instruction();
        wait_instruction();

        if (dut.register_file.registers[5] === 32'h11111111)
            $display("TEST5A MULTI LDA PASS");
        else
            $display("TEST5A MULTI LDA FAIL");

        if (dut.register_file.registers[6] === 32'h22222222)
            $display("TEST5B MULTI LDA PASS");
        else
            $display("TEST5B MULTI LDA FAIL");

        if (dut.register_file.registers[7] === 32'h33333333)
            $display("TEST5C MULTI LDA PASS");
        else
            $display("TEST5C MULTI LDA FAIL");

        // =====================================================
        // TEST 6
        // OVERWRITE EXISTING REGISTER VALUE
        // =====================================================

        reset_cpu();

        // Force initial register value
        dut.register_file.registers[1] = 32'hAAAAAAAA;

        dut.random_access_memory.mem[0]  = 32'h80100090;
        dut.random_access_memory.mem[144] = 32'h55555555;

        wait_instruction();

        if (dut.register_file.registers[1] === 32'h55555555)
            $display("TEST6 OVERWRITE PASS");
        else begin
            $display("TEST6 OVERWRITE FAIL");
            $display("Expected: 55555555");
            $display("Got     : %h",
                dut.register_file.registers[1]);
        end

        // =====================================================
        // TEST 7
        // ENSURE OTHER REGISTERS UNCHANGED
        // =====================================================

        reset_cpu();

        dut.register_file.registers[8] = 32'h12345678;
        dut.register_file.registers[9] = 32'hCAFEBABE;

        dut.random_access_memory.mem[0]  = 32'h80A000A0;
        dut.random_access_memory.mem[160] = 32'h0BADF00D;

        wait_instruction();

        if (dut.register_file.registers[8] === 32'h12345678)
            $display("TEST7A UNCHANGED REG PASS");
        else
            $display("TEST7A UNCHANGED REG FAIL");

        if (dut.register_file.registers[9] === 32'hCAFEBABE)
            $display("TEST7B UNCHANGED REG PASS");
        else
            $display("TEST7B UNCHANGED REG FAIL");

        if (dut.register_file.registers[10] === 32'h0BADF00D)
            $display("TEST7C TARGET REG PASS");
        else
            $display("TEST7C TARGET REG FAIL");

        // =====================================================
        // TEST 8
        // VERIFY PC ADVANCES
        // =====================================================

        reset_cpu();

        dut.random_access_memory.mem[0]  = 32'h80100010;
        dut.random_access_memory.mem[16] = 32'hABCD1234;

        wait_instruction();

        if (dut.pc === 20'd1)
            $display("TEST8 PC ADVANCE PASS");
        else begin
            $display("TEST8 PC ADVANCE FAIL");
            $display("PC = %d", dut.pc);
        end

        // =====================================================
        // TEST 9
        // VERIFY FLAGS UNCHANGED
        // =====================================================

        reset_cpu();

        dut.flags = 4'b1010;

        dut.random_access_memory.mem[0]  = 32'h80100010;
        dut.random_access_memory.mem[16] = 32'h12345678;

        wait_instruction();

        if (dut.flags === 4'b1010)
            $display("TEST9 FLAGS PRESERVED PASS");
        else begin
            $display("TEST9 FLAGS PRESERVED FAIL");
            $display("Flags = %b", dut.flags);
        end

        // =====================================================
        // TEST COMPLETE
        // =====================================================

        $display("ALL LDA TESTS COMPLETE");

        $finish;
    end

endmodule