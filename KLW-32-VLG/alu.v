module alu (
    input [31:0] a,
    input [31:0] b,
    input [3:0] op,
    output reg [31:0] res,
    output reg [3:0] flags
);

// Definitions for ALU OPS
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

always @(*) begin
    flags = 4'h0;
    res   = 32'h0;
    case(op)
        ALU_ADD: begin
            res = a + b;
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
            flags[2] = (res < a);   // If res < a, carry
            flags[3] = ((~(a ^ b) & (a ^ res) & 32'h80000000) != 0);
            /* If the top bit is the same in a,b but different in
               a,res then overflow has occured. */
        end
        ALU_SUB: begin
            res = a - b;
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
            flags[2] = (a < b);     // If a < b, carry
            flags[3] = (((a ^ b) & (a ^ res) & 32'h80000000) != 0);
            /* If the top bit is the different in a,b and different in
               a,res then overflow has occured. */
        end
        ALU_MUL: begin
            res = a * b;
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
        end
        // Unsigned division. Signed division is not supported;
        // programmers must implement it in software.
        ALU_DIV: begin
            if (b == 0) begin
                flags[3] = 1;
            end
            else begin
                res = a / b;
                flags[0] = (res == 0);  // If is 0, set flag
                flags[1] = res[31];     // If top bit, it is negative
            end
        end
        ALU_AND: begin
            res = a & b;
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
        end
        ALU_IOR: begin
            res = a | b;
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
        end
        ALU_XOR: begin
            res = a ^ b;
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
        end
        ALU_NOT: begin
            res = ~a;
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
        end
        ALU_SHL: begin
            res = a << b[4:0];
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
        end
        ALU_SHR: begin
            res = a >> b[4:0];
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
        end
        ALU_ASR: begin
            res = $signed(a) >>> b[4:0]; 
            flags[0] = (res == 0);  // If is 0, set flag
            flags[1] = res[31];     // If top bit, it is negative
        end
    endcase
end
endmodule