// 11 different 32 bit Operations listed for ALU, space for 5 more
// a (op) b
// flags include ZNCV (zero, negative, carry, overflow)

module alu 
 (input logic [31:0] a,
  input logic [31:0] b,
  input logic [3:0] op,
  output logic [31:0] res,
  output logic [3:0] flags,
  output logic divZero);

    typedef enum logic [3:0] {
        ADD, SUB, MUL, DIV, 
        AND, IOR, XOR, NOT,
        SHL, SHR, ASR, PASSB
    } alu_op_t;

    always_comb begin
        res = '0; flags = 4'b0; divZero = 1'b0;
        unique case (op)
            ADD: begin
                res = a + b;
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = (res < a);
                flags[3] = (a[31] == b[31]) && (res[31] != a[31]);
            end
            SUB: begin
                res = a - b;
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = (a < b);
                flags[3] = (a[31] != b[31]) && (res[31] != a[31]);
            end
            MUL: begin
                res = a * b;
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = 1'b0;
                flags[3] = 1'b0;
            end
            DIV: begin
                if (b == 0) begin
                    res = '0;
                    flags[3] = 1'b1;
                    divZero = 1'b1;
                end else begin
                    res = a / b;
                    flags[0] = (res == 0);
                    flags[1] = res[31];
                    flags[2] = 1'b0;
                    flags[3] = 1'b0;
                end
            end
            AND: begin
                res = a & b;
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = 1'b0;
                flags[3] = 1'b0;
            end
            IOR: begin
                res = a | b;
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = 1'b0;
                flags[3] = 1'b0;
            end
            XOR: begin
                res = a ^ b;
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = 1'b0;
                flags[3] = 1'b0;
            end
            NOT: begin
                res = ~a;
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = 1'b0;
                flags[3] = 1'b0;
            end
            SHL: begin
                res = a << b[4:0];
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = 1'b0;
                flags[3] = 1'b0;
            end
            SHR: begin
                res = a >> b[4:0];
                flags[0] = (res == 0);
                flags[1] = res[31];
                flags[2] = 1'b0;
                flags[3] = 1'b0;
            end
            ASR: begin
                res = $signed(a) >>> b[4:0];
                flags[0] = (res == 0); 
                flags[1] = res[31];
                flags[2] = 1'b0;
                flags[3] = 1'b0;
            end
            PASSB: begin
                res = b;
                flags[0] = (res == 0);
                flags[1] = res[31];
            end
            default: ;
        endcase
    end
endmodule: alu