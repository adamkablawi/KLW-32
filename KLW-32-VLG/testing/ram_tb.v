module ram_tb;
    reg         clk;
    reg         write_enable;
    reg  [19:0] dtn_addr;
    reg  [31:0] write_data;
    wire [31:0] read_data;

    // Small RAM for fast simulation
    ram #(.WORDS(256)) uut (
        .clk(clk),
        .write_enable(write_enable),
        .dtn_addr(dtn_addr),
        .write_data(write_data),
        .read_data(read_data)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    integer pass_count;
    integer fail_count;

    // Write a value and disable write enable after
    task write_mem;
        input [19:0] address;
        input [31:0] value;
        begin
            dtn_addr     = address;
            write_data   = value;
            write_enable = 1;
            @(posedge clk); #1;
            write_enable = 0;
        end
    endtask

    // Set address, wait one cycle for RAM to respond, check result
    task check_mem;
        input [19:0] address;
        input [31:0] expected;
        input [127:0] label;
        begin
            dtn_addr     = address;
            write_enable = 0;
            @(posedge clk); #1;
            if (read_data === expected) begin
                $display("  PASS: %s | mem[%0d] = %08h", label, address, read_data);
                pass_count = pass_count + 1;
            end else begin
                $display("  FAIL: %s | mem[%0d] = %08h, expected %08h",
                          label, address, read_data, expected);
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("ram.vcd");
        $dumpvars(0, ram_tb);

        pass_count   = 0;
        fail_count   = 0;
        write_enable = 0;
        dtn_addr     = 0;
        write_data   = 0;
        #10;

        // ── Basic writes and reads ────────────────────────────────────────
        $display("\n--- Basic write and read ---");
        write_mem(20'd0,   32'hDEADBEEF);
        write_mem(20'd1,   32'hCAFEBABE);
        write_mem(20'd255, 32'h12345678);

        check_mem(20'd0,   32'hDEADBEEF, "addr 0");
        check_mem(20'd1,   32'hCAFEBABE, "addr 1");
        check_mem(20'd255, 32'h12345678, "addr 255");

        // ── Unwritten memory reads as 0 ───────────────────────────────────
        $display("\n--- Unwritten addresses ---");
        check_mem(20'd50,  32'd0, "addr 50 unwritten");
        check_mem(20'd100, 32'd0, "addr 100 unwritten");
        check_mem(20'd200, 32'd0, "addr 200 unwritten");

        // ── Overwrite ─────────────────────────────────────────────────────
        $display("\n--- Overwrite ---");
        write_mem(20'd0, 32'd1);
        check_mem(20'd0, 32'd1, "addr 0 overwritten");
        write_mem(20'd0, 32'hFFFFFFFF);
        check_mem(20'd0, 32'hFFFFFFFF, "addr 0 overwritten again");

        // ── Write enable blocked ──────────────────────────────────────────
        $display("\n--- Write enable blocked ---");
        // addr 1 = CAFEBABE, try to overwrite without enabling write
        dtn_addr     = 20'd1;
        write_data   = 32'hDEADDEAD;
        write_enable = 0;
        @(posedge clk); #1;
        check_mem(20'd1, 32'hCAFEBABE, "WE=0 blocked");

        // ── Adjacent address isolation ────────────────────────────────────
        $display("\n--- Adjacent address isolation ---");
        write_mem(20'd10, 32'hAAAAAAAA);
        write_mem(20'd11, 32'hBBBBBBBB);
        write_mem(20'd12, 32'hCCCCCCCC);
        check_mem(20'd9,  32'd0,        "addr 9 unaffected");
        check_mem(20'd10, 32'hAAAAAAAA, "addr 10");
        check_mem(20'd11, 32'hBBBBBBBB, "addr 11");
        check_mem(20'd12, 32'hCCCCCCCC, "addr 12");
        check_mem(20'd13, 32'd0,        "addr 13 unaffected");

        // ── Write then immediately read same address ───────────────────────
        $display("\n--- Write then read same address ---");
        write_mem(20'd20, 32'hABCD1234);
        check_mem(20'd20, 32'hABCD1234, "addr 20 same cycle");

        // ── Multiple writes, verify all persist ───────────────────────────
        $display("\n--- Multiple addresses persist ---");
        begin : write_block
            integer i;
            for (i = 0; i < 16; i = i + 1)
                write_mem(i[19:0], i * 32'd1111);
        end
        begin : check_block
            integer i;
            for (i = 0; i < 16; i = i + 1) begin
                dtn_addr     = i[19:0];
                write_enable = 0;
                @(posedge clk); #1;
                if (read_data === i * 32'd1111) begin
                    $display("  PASS: mem[%0d] = %0d", i, read_data);
                    pass_count = pass_count + 1;
                end else begin
                    $display("  FAIL: mem[%0d] = %0d, expected %0d",
                              i, read_data, i * 32'd1111);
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