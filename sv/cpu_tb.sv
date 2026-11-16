module tb;
    logic clk = 0, rst = 1, halt;
    cpu dut (.*);

    always #5 clk = ~clk;

    initial begin
        $readmemh("program.hex", dut.dp.u_mem.u_ram.M);
        #12 rst = 0;
        wait (halt);
        #10;
        for (int i = 0; i < 16; i++)
            $display("R%0d: %08h", i, dut.dp.rf.out[i]);
        $display("FLAGS: %h", dut.dp.flags);
        $finish;
    end

    initial begin #2_000_000; $display("TIMEOUT"); $finish; end
endmodule: tb