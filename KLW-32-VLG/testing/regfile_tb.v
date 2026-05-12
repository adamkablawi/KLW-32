module regfile_tb;
    reg         clk;
    reg         write_enable;
    reg  [3:0]  dtn_reg;
    reg  [31:0] write_data;
    reg  [3:0]  src_reg1;
    reg  [3:0]  src_reg2;
    wire [31:0] data_1;
    wire [31:0] data_2;

    regfile uut(
        .clk(clk),
        .write_enable(write_enable),
        .dtn_reg(dtn_reg),
        .write_data(write_data),
        .src_reg1(src_reg1),
        .src_reg2(src_reg2),
        .data_1(data_1),
        .data_2(data_2)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    integer pass_count;
    integer fail_count;

    // Write a value into a register and disable write enable after
    task write_reg;
        input [3:0]  addr;
        input [31:0] value;
        begin
            dtn_reg    = addr;
            write_data = value;
            write_enable = 1;
            @(posedge clk); #1;
            write_enable = 0;
        end
    endtask

    // Check data_1 port (src_reg1)
    task check_port1;
        input [3:0]  addr;
        input [31:0] expected;
        input [127:0] label;
        begin
            src_reg1 = addr;
            #1;
            if (data_1 === expected) begin
                $display("  PASS: %s | R[%0d] = %08h", label, addr, data_1);
                pass_count = pass_count + 1;
            end else begin
                $display("  FAIL: %s | R[%0d] = %08h, expected %08h",
                          label, addr, data_1, expected);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // Check data_2 port (src_reg2)
    task check_port2;
        input [3:0]  addr;
        input [31:0] expected;
        input [127:0] label;
        begin
            src_reg2 = addr;
            #1;
            if (data_2 === expected) begin
                $display("  PASS: %s | R[%0d] = %08h", label, addr, data_2);
                pass_count = pass_count + 1;
            end else begin
                $display("  FAIL: %s | R[%0d] = %08h, expected %08h",
                          label, addr, data_2, expected);
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("regfile.vcd");
        $dumpvars(0, regfile_tb);

        pass_count   = 0;
        fail_count   = 0;
        write_enable = 0;
        dtn_reg      = 0;
        write_data   = 0;
        src_reg1     = 0;
        src_reg2     = 0;
        #10;

        // ── Basic writes and reads ────────────────────────────────────────
        $display("\n--- Basic write and read ---");
        write_reg(4'd0,  32'd42);
        write_reg(4'd1,  32'd100);
        write_reg(4'd2,  32'hDEADBEEF);
        write_reg(4'd15, 32'd999);

        check_port1(4'd0,  32'd42,         "R0 via port1");
        check_port1(4'd1,  32'd100,        "R1 via port1");
        check_port1(4'd2,  32'hDEADBEEF,   "R2 via port1");
        check_port1(4'd15, 32'd999,        "R15 via port1");

        check_port2(4'd0,  32'd42,         "R0 via port2");
        check_port2(4'd1,  32'd100,        "R1 via port2");
        check_port2(4'd2,  32'hDEADBEEF,   "R2 via port2");
        check_port2(4'd15, 32'd999,        "R15 via port2");

        // ── Simultaneous dual port read ───────────────────────────────────
        $display("\n--- Simultaneous dual port read ---");
        src_reg1 = 4'd0;   // R0 = 42
        src_reg2 = 4'd15;  // R15 = 999
        #1;
        if (data_1 === 32'd42 && data_2 === 32'd999) begin
            $display("  PASS: dual read | port1=R0=%0d port2=R15=%0d", data_1, data_2);
            pass_count = pass_count + 1;
        end else begin
            $display("  FAIL: dual read | port1=%0d (expect 42) port2=%0d (expect 999)",
                      data_1, data_2);
            fail_count = fail_count + 1;
        end

        // Both ports reading the same register
        src_reg1 = 4'd2;
        src_reg2 = 4'd2;
        #1;
        if (data_1 === 32'hDEADBEEF && data_2 === 32'hDEADBEEF) begin
            $display("  PASS: both ports read R2 = DEADBEEF");
            pass_count = pass_count + 1;
        end else begin
            $display("  FAIL: both ports R2 | port1=%08h port2=%08h", data_1, data_2);
            fail_count = fail_count + 1;
        end

        // ── Write enable blocked ──────────────────────────────────────────
        $display("\n--- Write enable blocked ---");
        // Try to overwrite R0=42 with 9999 without enabling write
        dtn_reg    = 4'd0;
        write_data = 32'd9999;
        write_enable = 0;
        @(posedge clk); #1;
        check_port1(4'd0, 32'd42, "WE=0 blocked");

        // ── Overwrite ─────────────────────────────────────────────────────
        $display("\n--- Overwrite ---");
        write_reg(4'd0, 32'hCAFEBABE);
        check_port1(4'd0, 32'hCAFEBABE, "R0 overwritten");
        check_port2(4'd0, 32'hCAFEBABE, "R0 overwritten port2");

        // ── No address bleed ─────────────────────────────────────────────
        $display("\n--- Address isolation ---");
        // Write to R5, make sure R4 and R6 unchanged (still 0)
        write_reg(4'd5, 32'hAAAAAAAA);
        check_port1(4'd4, 32'd0,        "R4 unaffected");
        check_port1(4'd5, 32'hAAAAAAAA, "R5 written");
        check_port1(4'd6, 32'd0,        "R6 unaffected");

        // ── Write and read same register in sequence ──────────────────────
        $display("\n--- Sequential writes to same register ---");
        write_reg(4'd7, 32'd1);
        check_port1(4'd7, 32'd1,   "R7 = 1");
        write_reg(4'd7, 32'd2);
        check_port1(4'd7, 32'd2,   "R7 = 2");
        write_reg(4'd7, 32'd1000);
        check_port1(4'd7, 32'd1000, "R7 = 1000");

        // ── All 16 registers ─────────────────────────────────────────────
        $display("\n--- Write all 16 registers ---");
        begin : write_all
            integer i;
            for (i = 0; i < 16; i = i + 1)
                write_reg(i[3:0], i * 32'd111);
        end
        begin : check_all
            integer i;
            for (i = 0; i < 16; i = i + 1) begin
                src_reg1 = i[3:0];
                #1;
                if (data_1 === i * 32'd111) begin
                    $display("  PASS: R[%0d] = %0d", i, data_1);
                    pass_count = pass_count + 1;
                end else begin
                    $display("  FAIL: R[%0d] = %0d, expected %0d",
                              i, data_1, i * 32'd111);
                    fail_count = fail_count + 1;
                end
            end
        end

        // ── Summary ───────────────────────────────────────────────────────
        $display("\n=== SUMMARY ===");
        $display("Passed: %0d", pass_count);
        $display("Failed: %0d", fail_count);
        if (fail_count == 0)
            $display("ALL TESTS PASSED");
        else
            $display("SOME TESTS FAILED");

        $finish;
    end
endmodule