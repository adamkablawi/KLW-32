module alu_tb;
    reg  [31:0] a, b;
    reg  [3:0]  op;
    wire [31:0] res;
    wire [3:0]  flags;

    alu uut (.a(a), .b(b), .op(op), .res(res), .flags(flags));

    integer pass_count;
    integer fail_count;

    task check_res;
        input [31:0] expected_res;
        input [3:0]  expected_flags;
        input [127:0] label;
        begin
            if (res === expected_res && flags === expected_flags) begin
                $display("  PASS: %s | res=%08h flags=%b", label, res, flags);
                pass_count = pass_count + 1;
            end else begin
                if (res !== expected_res)
                    $display("  FAIL: %s | res=%08h expected=%08h", label, res, expected_res);
                if (flags !== expected_flags)
                    $display("  FAIL: %s | flags=%b expected=%b", label, flags, expected_flags);
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("alu.vcd");
        $dumpvars(0, alu_tb);
        pass_count = 0;
        fail_count = 0;

        // ── ADD ──────────────────────────────────────────────────────────
        $display("\n--- ADD (op=0) ---");

        // Normal add
        a = 32'd10; b = 32'd5; op = 4'h0; #10;
        check_res(32'd15, 4'b0000, "10 + 5 = 15");

        // Zero result
        a = 32'd0; b = 32'd0; op = 4'h0; #10;
        check_res(32'd0, 4'b0001, "0 + 0 = 0  Z");

        // Carry: 0xFFFFFFFF + 1 wraps to 0, C and Z set
        a = 32'hFFFFFFFF; b = 32'd1; op = 4'h0; #10;
        check_res(32'h00000000, 4'b0101, "0xFFFFFFFF+1 carry+zero");

        // Overflow: two large positives -> negative result
        // 0x7FFFFFFF + 1 = 0x80000000 (most negative)
        a = 32'h7FFFFFFF; b = 32'd1; op = 4'h0; #10;
        check_res(32'h80000000, 4'b1010, "0x7FFFFFFF+1 overflow+neg");

        // Negative result, no overflow
        a = 32'hFFFFFFFE; b = 32'd1; op = 4'h0; #10;
        check_res(32'hFFFFFFFF, 4'b0010, "0xFFFFFFFE+1 neg+carry");

        // ── SUB ──────────────────────────────────────────────────────────
        $display("\n--- SUB (op=1) ---");

        // Normal sub
        a = 32'd100; b = 32'd30; op = 4'h1; #10;
        check_res(32'd70, 4'b0000, "100 - 30 = 70");

        // Zero result
        a = 32'd5; b = 32'd5; op = 4'h1; #10;
        check_res(32'd0, 4'b0001, "5 - 5 = 0  Z");

        // Borrow: 0 - 1, result = 0xFFFFFFFF, C and N set
        a = 32'd0; b = 32'd1; op = 4'h1; #10;
        check_res(32'hFFFFFFFF, 4'b0110, "0 - 1 borrow+neg");

        // Overflow: large negative minus positive -> positive
        // 0x80000000 - 1 = 0x7FFFFFFF
        a = 32'h80000000; b = 32'd1; op = 4'h1; #10;
        check_res(32'h7FFFFFFF, 4'b1000, "0x80000000-1 overflow");

        // ── MUL ──────────────────────────────────────────────────────────
        $display("\n--- MUL (op=2) ---");

        a = 32'd6;  b = 32'd7;  op = 4'h2; #10;
        check_res(32'd42, 4'b0000, "6 * 7 = 42");

        a = 32'd0;  b = 32'd999; op = 4'h2; #10;
        check_res(32'd0, 4'b0001, "0 * 999 = 0  Z");

        a = 32'd1000; b = 32'd1000; op = 4'h2; #10;
        check_res(32'd1000000, 4'b0000, "1000 * 1000 = 1000000");

        // ── DIV ──────────────────────────────────────────────────────────
        $display("\n--- DIV (op=3) ---");

        a = 32'd42; b = 32'd6; op = 4'h3; #10;
        check_res(32'd7, 4'b0000, "42 / 6 = 7");

        a = 32'd100; b = 32'd3; op = 4'h3; #10;
        check_res(32'd33, 4'b0000, "100 / 3 = 33 (truncated)");

        // Divide by zero: res stays 0, V flag set
        a = 32'd42; b = 32'd0; op = 4'h3; #10;
        check_res(32'd0, 4'b1000, "42 / 0 = V flag");

        // ── AND ──────────────────────────────────────────────────────────
        $display("\n--- AND (op=4) ---");

        a = 32'hFF00FF00; b = 32'h0F0F0F0F; op = 4'h4; #10;
        check_res(32'h0F000F00, 4'b0000, "FF00FF00 & 0F0F0F0F");

        // AND to zero
        a = 32'hF0F0F0F0; b = 32'h0F0F0F0F; op = 4'h4; #10;
        check_res(32'h00000000, 4'b0001, "F0F0F0F0 & 0F0F0F0F = 0");

        // ── IOR ──────────────────────────────────────────────────────────
        $display("\n--- IOR (op=5) ---");

        a = 32'hF0F0F0F0; b = 32'h0F0F0F0F; op = 4'h5; #10;
        check_res(32'hFFFFFFFF, 4'b0010, "F0F0F0F0 | 0F0F0F0F = FF..FF  N");

        a = 32'h00000000; b = 32'h00000000; op = 4'h5; #10;
        check_res(32'h00000000, 4'b0001, "0 | 0 = 0  Z");

        // ── XOR ──────────────────────────────────────────────────────────
        $display("\n--- XOR (op=6) ---");

        a = 32'hFFFFFFFF; b = 32'hFFFFFFFF; op = 4'h6; #10;
        check_res(32'h00000000, 4'b0001, "FF..FF ^ FF..FF = 0  Z");

        a = 32'hF0F0F0F0; b = 32'h0F0F0F0F; op = 4'h6; #10;
        check_res(32'hFFFFFFFF, 4'b0010, "F0F0F0F0 ^ 0F0F0F0F = FF..FF  N");

        // ── NOT ──────────────────────────────────────────────────────────
        $display("\n--- NOT (op=7) ---");

        a = 32'h00000000; b = 32'd0; op = 4'h7; #10;
        check_res(32'hFFFFFFFF, 4'b0010, "~0 = 0xFFFFFFFF  N");

        a = 32'hFFFFFFFF; b = 32'd0; op = 4'h7; #10;
        check_res(32'h00000000, 4'b0001, "~0xFFFFFFFF = 0  Z");

        a = 32'hF0F0F0F0; b = 32'd0; op = 4'h7; #10;
        check_res(32'h0F0F0F0F, 4'b0000, "~F0F0F0F0 = 0F0F0F0F");

        // ── SHL ──────────────────────────────────────────────────────────
        $display("\n--- SHL (op=8) ---");

        a = 32'd1; b = 32'd1; op = 4'h8; #10;
        check_res(32'd2, 4'b0000, "1 << 1 = 2");

        a = 32'd1; b = 32'd8; op = 4'h8; #10;
        check_res(32'd256, 4'b0000, "1 << 8 = 256");

        // Shift to zero
        a = 32'd1; b = 32'd32; op = 4'h8; #10;
        check_res(32'd0, 4'b0001, "1 << 32 = 0  Z");

        // ── SHR ──────────────────────────────────────────────────────────
        $display("\n--- SHR (op=9) ---");

        a = 32'd256; b = 32'd4; op = 4'h9; #10;
        check_res(32'd16, 4'b0000, "256 >> 4 = 16");

        // SHR on negative: top bit zero-filled
        a = 32'h80000000; b = 32'd1; op = 4'h9; #10;
        check_res(32'h40000000, 4'b0000, "0x80000000 >> 1 = 0x40000000");

        // ── ASR ──────────────────────────────────────────────────────────
        $display("\n--- ASR (op=A) ---");

        // Negative number: sign bit preserved
        a = 32'hFFFFFF80; b = 32'd2; op = 4'hA; #10;
        check_res(32'hFFFFFFE0, 4'b0010, "0xFFFFFF80 >>> 2 = 0xFFFFFFE0  N");

        // Positive number: same as SHR
        a = 32'h00000080; b = 32'd2; op = 4'hA; #10;
        check_res(32'h00000020, 4'b0000, "0x80 >>> 2 = 0x20");

        // ASR -8 by 1 = -4
        a = 32'hFFFFFFF8; b = 32'd1; op = 4'hA; #10;
        check_res(32'hFFFFFFFC, 4'b0010, "-8 >>> 1 = -4  N");

        // ── SUMMARY ──────────────────────────────────────────────────────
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