# KLW-32 Instruction Decode Manual

Nov 16, 2026 · @Adam

## Overview

This manual decodes all 40 KLW-32 opcodes into fields, behavior, flag effects and per-subcycle control signals for the `datapath` module. The C emulator (`main.c`) and assembler (`asm.py`) are the source of truth; where they disagree with the README, this manual follows the code.

**Timing convention.** In subcycle N the control unit drives its signals; every register and memory write happens on the clock edge that ends subcycle N. Memory reads are synchronous: assert `memRE` in subcycle N with MAR valid, and the word is on `memOut` during subcycle N+1.

**Reset state** (from `main()`): PC = 0, MAR = 0, R15 (SP) = 0x80000, FLAGS = 0, all other registers 0. Execution starts at address 0. The RTL resets SP to the top of its smaller RAM instead (0x01000 with the default 4K words; see `sv/mem.sv`).

**Word addressing.** Every address names one 32-bit word, so PC advances by 1 per instruction. Addresses are 20 bits; the emulator masks every address to 20 bits.

**Architectural vs. cycle-exact match.** The emulator does a memory read and the ALU operation in the same subcycle (5). With synchronous RAM the RTL can't, so memory-operand instructions use subcycles 5–7. Register and memory state at the end of every instruction still matches the emulator; compare traces per instruction, not per subcycle.

## Encoding formats

Every instruction is one 32-bit word with the opcode in bits \[31:24\]; the other fields sit at fixed positions, so the datapath extracts all of them continuously and the control unit picks which to use.

| Format | Bit layout | Used by |
| --- | --- | --- |
| None | `[opcode:8][unused:24]` | NOP, HLT, RET |
| R-only | `[opcode:8][rd:4][unused:20]` | NOT, PUSH, POP |
| R-R | `[opcode:8][rd:4][rs:4][unused:16]` | MOV, ADD/SUB/MUL/DIV/AND/IOR/XOR/CMP (register form) |
| R-IMM | `[opcode:8][rd:4][unused:8][imm12:12]` | LDI, ADDI, SUBI, CMPI |
| SHIFT | `[opcode:8][rd:4][unused:15][shamt:5]` | SHL, SHR, ASR |
| M (memory) | `[opcode:8][rd:4][addr:20]` | ADD/SUB/MUL/DIV/AND/IOR/XOR/CMP (memory form), LDA, STA |
| INDEXED | `[opcode:8][rd:4][rb:4][ri:4][unused:12]` | LDX, STX |
| JUMP | `[opcode:8][unused:4][addr:20]` | JMP, JEQ, JNE, JLT, JGE, CALL |

The assembler range-checks jump targets to 20 bits, so bits \[23:20\] of a jump are always 0; the README's "addr:24 masked to 20" describes the emulator's mask, not the encoding.

**Field extraction (datapath, continuous):**

```systemverilog
assign opcode = ir_q[31:24];
assign rd     = ir_q[23:20];   // also the source register for STA, STX, PUSH
assign rs     = ir_q[19:16];   // also rb for LDX/STX
assign ri     = ir_q[15:12];
assign addr20 = ir_q[19:0];
assign imm32  = {{20{ir_q[11]}}, ir_q[11:0]};   // sign-extended imm12
assign shamt  = ir_q[4:0];
```

## Opcode map

KLW-32 defines 40 opcodes; any other opcode halts the machine in subcycle 5. Flag column key: **arith** = ZNCV from the add/sub rules, **logical** = Z and N from the result with C = V = 0, **—** = flags unchanged (see Flag behavior).

| Opcode | Assembly | Format | Operation | Flags |
| --- | --- | --- | --- | --- |
| 0x00 | `NOP` | None | no operation | — |
| 0x01 | `HLT` | None | stop the CPU | — |
| 0x02 | `ADD Rd, addr` | M | Rd ← Rd + M\[addr\] | arith (add) |
| 0x03 | `SUB Rd, addr` | M | Rd ← Rd − M\[addr\] | arith (sub) |
| 0x04 | `MUL Rd, addr` | M | Rd ← low 32 bits of Rd × M\[addr\] | logical |
| 0x05 | `DIV Rd, addr` | M | Rd ← Rd ÷ M\[addr\], unsigned | logical; divisor 0 → Rd unchanged, FLAGS = V only |
| 0x06 | `AND Rd, addr` | M | Rd ← Rd & M\[addr\] | logical |
| 0x07 | `IOR Rd, addr` | M | Rd ← Rd \| M\[addr\] | logical |
| 0x08 | `XOR Rd, addr` | M | Rd ← Rd ^ M\[addr\] | logical |
| 0x09 | `NOT Rd` | R-only | Rd ← \~Rd | logical |
| 0x0A | `SHL Rd, n` | SHIFT | Rd ← Rd << n | logical |
| 0x0B | `SHR Rd, n` | SHIFT | Rd ← Rd >> n, zero fill | logical |
| 0x0C | `ASR Rd, n` | SHIFT | Rd ← Rd >>> n, sign fill | logical |
| 0x0D | `CMP Rd, addr` | M | flags of Rd − M\[addr\]; no write | arith (sub) |
| 0x0E | `MOV Rd, Rs` | R-R | Rd ← Rs | logical (on the moved value) |
| 0x0F | `LDI Rd, imm` | R-IMM | Rd ← sign\_extend(imm12) | logical (on the loaded value) |
| 0x10 | `PUSH Rs` | R-only | SP ← SP − 1; M\[SP\] ← Rs | — |
| 0x11 | `POP Rd` | R-only | Rd ← M\[SP\]; SP ← SP + 1 | — |
| 0x20 | `ADD Rd, Rs` | R-R | Rd ← Rd + Rs | arith (add) |
| 0x21 | `SUB Rd, Rs` | R-R | Rd ← Rd − Rs | arith (sub) |
| 0x22 | `MUL Rd, Rs` | R-R | Rd ← low 32 bits of Rd × Rs | logical |
| 0x23 | `DIV Rd, Rs` | R-R | Rd ← Rd ÷ Rs, unsigned | logical; Rs = 0 → Rd unchanged, FLAGS = V only |
| 0x24 | `AND Rd, Rs` | R-R | Rd ← Rd & Rs | logical |
| 0x25 | `IOR Rd, Rs` | R-R | Rd ← Rd \| Rs | logical |
| 0x26 | `XOR Rd, Rs` | R-R | Rd ← Rd ^ Rs | logical |
| 0x27 | `CMP Rd, Rs` | R-R | flags of Rd − Rs; no write | arith (sub) |
| 0x28 | `ADDI Rd, imm` | R-IMM | Rd ← Rd + sign\_extend(imm12) | arith (add) |
| 0x29 | `SUBI Rd, imm` | R-IMM | Rd ← Rd − sign\_extend(imm12) | arith (sub) |
| 0x2A | `CMPI Rd, imm` | R-IMM | flags of Rd − sign\_extend(imm12); no write | arith (sub) |
| 0x30 | `LDX Rd, Rb, Ri` | INDEXED | Rd ← M\[Rb + Ri\] | — |
| 0x31 | `STX Rs, Rb, Ri` | INDEXED | M\[Rb + Ri\] ← Rs (Rs in the rd field) | — |
| 0x80 | `LDA Rd, addr` | M | Rd ← M\[addr\] | — |
| 0x81 | `STA Rs, addr` | M | M\[addr\] ← Rs (Rs in the rd field) | — |
| 0xC0 | `JMP addr` | JUMP | PC ← addr | — |
| 0xC1 | `JEQ addr` | JUMP | if Z: PC ← addr | — |
| 0xC2 | `JNE addr` | JUMP | if !Z: PC ← addr | — |
| 0xC3 | `JLT addr` | JUMP | if N ≠ V: PC ← addr | — |
| 0xC4 | `JGE addr` | JUMP | if N = V: PC ← addr | — |
| 0xC5 | `CALL addr` | JUMP | SP ← SP − 1; M\[SP\] ← PC; PC ← addr | — |
| 0xC6 | `RET` | None | PC ← M\[SP\]\[19:0\]; SP ← SP + 1 | — |

CALL pushes the PC as it stands after the subcycle-1 increment, which is already the return address. All memory addresses, including Rb + Ri and SP, are masked to 20 bits.

## Flag behavior

FLAGS is written whole by every flag-setting instruction (the emulator assigns `FLAGS = 0` first), so `flgLd = 1` loads all four bits from the ALU. Bit order: Z = bit 0, N = bit 1, C = bit 2, V = bit 3.

| Rule | Instructions | Z | N | C | V |
| --- | --- | --- | --- | --- | --- |
| arith (add) | ADD, ADDI | res = 0 | res\[31\] | res < a (carry out) | a\[31\] = b\[31\] and res\[31\] ≠ a\[31\] |
| arith (sub) | SUB, SUBI, CMP, CMPI | res = 0 | res\[31\] | a < b (borrow) | a\[31\] ≠ b\[31\] and res\[31\] ≠ a\[31\] |
| logical | MUL, DIV (b ≠ 0), AND, IOR, XOR, NOT, SHL, SHR, ASR, MOV, LDI | res = 0 | res\[31\] | 0 | 0 |
| divide by zero | DIV with divisor 0 | 0 | 0 | 0 | 1 |
| unchanged | NOP, HLT, PUSH, POP, LDX, STX, LDA, STA, all jumps, CALL, RET | — | — | — | — |

Two cases are easy to get wrong in RTL:

- **MOV and LDI set flags; LDA, LDX and POP do not.** A load from memory leaves FLAGS alone, but moving or loading an immediate updates Z and N and clears C and V.
- **Divide by zero sets Z = 0** even though nothing useful is in the result, and it does not write Rd.

## Control signal reference

These are the `datapath` inputs the control FSM drives. Any signal not listed for a subcycle in the decode tables is 0 (load enables off, selects at their 0 value). Two selects need changes from the current `datapath` (marked **new**; see RTL changes).

| Signal | Width | Values |
| --- | --- | --- |
| `pcLd`, `marLd`, `irLd`, `flgLd`, `regWE` | 1 | load enable for PC, MAR, IR, FLAGS, register file |
| `memRE`, `memWE` | 1 | memory read (data on `memOut` next subcycle), memory write |
| `rs1Sel` | 2 | 0 rd · 1 rs/rb · 2 SP (R15) |
| `rs2Sel` | 1 | 0 rs · 1 ri |
| `aluSrcB` | 3 | 0 port 2 · 1 `memOut` · 2 imm32 · 3 shamt · 4 constant 1 |
| `aluOp` | 4 | 0 ADD · 1 SUB · 2 MUL · 3 DIV · 4 AND · 5 IOR · 6 XOR · 7 NOT · 8 SHL · 9 SHR · A ASR · B PASSB (**new**: res = b, logical flags) |
| `rfDstSel` | 1 | 0 rd · 1 SP (R15) |
| `rfWrSel` | 2 | 0 ALU · 1 `memOut` |
| `memDinSel` | 1 | 0 port 1 data · 1 PC |
| `pcSrc` | 2 | 0 PC + 1 · 1 addr20 · 2 `memOut[19:0]` |
| `marSrc` | 3 (**new**, was 2) | 0 PC · 1 addr20 · 2 ALU\[19:0\] · 3 port 1 data\[19:0\] · 4 next PC (`pc_d`) |
| `halt` | 1 | control output: stop the FSM |

The ALU's `a` input is always read port 1. The control unit also reads `opcode`, `flags` and a new datapath output `divZero` (port 2 or `memOut` is 0 during a DIV) to decide `regWE`.

## Per-instruction decode by subcycle

Every instruction shares subcycles 0–4 (fetch) and ends by setting MAR for the next fetch in subcycle 7. Only subcycles 5–7 depend on the opcode. Signals not listed are 0.

**Fetch (all opcodes):**

| Subcycle | Register transfer | Signals |
| --- | --- | --- |
| 0 | idle | — |
| 1 | PC ← PC + 1 | `pcLd`, `pcSrc` 0 |
| 2 | idle (emulator clears MBR; no RTL effect) | — |
| 3 | read M\[MAR\] | `memRE` |
| 4 | IR ← `memOut` | `irLd` |

**Execute (subcycles 5–7).** "MAR ← PC" means `marLd`, `marSrc` 0. In the ALU rows, `aluOp` is the instruction's own operation from the opcode map.

| Opcodes | Instruction | Subcycle 5 | Subcycle 6 | Subcycle 7 |
| --- | --- | --- | --- | --- |
| 0x20–0x26 | ADD/SUB/MUL/DIV/AND/IOR/XOR Rd, Rs | Rd ← Rd op Rs: `rs1Sel` 0, `rs2Sel` 0, `aluSrcB` 0, `aluOp`, `rfWrSel` 0, `regWE` (DIV: only if !`divZero`), `flgLd` | — | MAR ← PC |
| 0x27 | CMP Rd, Rs | same as above with `aluOp` SUB, **no** `regWE` | — | MAR ← PC |
| 0x28, 0x29 | ADDI, SUBI | Rd ← Rd op imm: `rs1Sel` 0, `aluSrcB` 2, `aluOp` ADD/SUB, `regWE`, `flgLd` | — | MAR ← PC |
| 0x2A | CMPI | `rs1Sel` 0, `aluSrcB` 2, `aluOp` SUB, `flgLd` | — | MAR ← PC |
| 0x09 | NOT Rd | `rs1Sel` 0, `aluOp` NOT, `regWE`, `flgLd` | — | MAR ← PC |
| 0x0A–0x0C | SHL/SHR/ASR Rd, n | `rs1Sel` 0, `aluSrcB` 3, `aluOp` SHL/SHR/ASR, `regWE`, `flgLd` | — | MAR ← PC |
| 0x0E | MOV Rd, Rs | `rs2Sel` 0, `aluSrcB` 0, `aluOp` PASSB, `regWE`, `flgLd` | — | MAR ← PC |
| 0x0F | LDI Rd, imm | `aluSrcB` 2, `aluOp` PASSB, `regWE`, `flgLd` | — | MAR ← PC |
| 0x02–0x08 | ADD/SUB/MUL/DIV/AND/IOR/XOR Rd, addr | MAR ← addr20: `marLd`, `marSrc` 1 | `memRE` | Rd ← Rd op `memOut`: `rs1Sel` 0, `aluSrcB` 1, `aluOp`, `regWE` (DIV: only if !`divZero`), `flgLd`; MAR ← PC |
| 0x0D | CMP Rd, addr | MAR ← addr20 | `memRE` | `rs1Sel` 0, `aluSrcB` 1, `aluOp` SUB, `flgLd`; MAR ← PC |
| 0x80 | LDA Rd, addr | MAR ← addr20 | `memRE` | Rd ← `memOut`: `rfWrSel` 1, `regWE`; MAR ← PC |
| 0x81 | STA Rs, addr | MAR ← addr20 | M\[MAR\] ← Rs: `rs1Sel` 0, `memDinSel` 0, `memWE` | MAR ← PC |
| 0x30 | LDX Rd, Rb, Ri | MAR ← Rb + Ri: `rs1Sel` 1, `rs2Sel` 1, `aluSrcB` 0, `aluOp` ADD, `marLd`, `marSrc` 2 (no `flgLd`) | `memRE` | Rd ← `memOut`: `rfWrSel` 1, `regWE`; MAR ← PC |
| 0x31 | STX Rs, Rb, Ri | MAR ← Rb + Ri (as LDX) | M\[MAR\] ← Rs: `rs1Sel` 0, `memDinSel` 0, `memWE` | MAR ← PC |
| 0x10 | PUSH Rs | SP ← SP − 1 and MAR ← SP − 1: `rs1Sel` 2, `aluSrcB` 4, `aluOp` SUB, `rfDstSel` 1, `regWE`, `marLd`, `marSrc` 2 | M\[MAR\] ← Rs: `rs1Sel` 0, `memDinSel` 0, `memWE` | MAR ← PC |
| 0x11 | POP Rd | MAR ← SP and SP ← SP + 1: `rs1Sel` 2, `marLd`, `marSrc` 3, `aluSrcB` 4, `aluOp` ADD, `rfDstSel` 1, `regWE` | `memRE` | Rd ← `memOut`: `rfWrSel` 1, `regWE`; MAR ← PC |
| 0xC0 | JMP addr | — | — | PC ← addr20 and MAR ← addr20: `pcLd`, `pcSrc` 1, `marLd`, `marSrc` 1 |
| 0xC1–0xC4 | JEQ/JNE/JLT/JGE addr | — | — | taken: as JMP. Not taken: MAR ← PC. Taken when Z / !Z / N ≠ V / N = V |
| 0xC5 | CALL addr | SP ← SP − 1 and MAR ← SP − 1 (as PUSH) | M\[MAR\] ← PC: `memDinSel` 1, `memWE` | PC ← addr20 and MAR ← addr20 (as JMP) |
| 0xC6 | RET | MAR ← SP and SP ← SP + 1 (as POP) | `memRE` | PC ← `memOut[19:0]` and MAR ← new PC: `pcLd`, `pcSrc` 2, `marLd`, `marSrc` 4 |
| 0x00 | NOP | — | — | MAR ← PC |
| 0x01 | HLT | `halt` | — | — |
| other | undefined | `halt` | — | — |

Address arithmetic (LDX, STX, PUSH, POP, CALL, RET) runs through the ALU with `flgLd` = 0, so FLAGS is untouched as the opcode map requires.

One known mismatch: `POP SP` leaves SP = M\[SP\] in this RTL but M\[SP\] + 1 in the emulator, because the emulator increments SP after writing Rd. Treat `POP SP` as unsupported, or add a subcycle if you need it.

## RTL changes required to match the emulator

Six changes to the current `alu`, `datapath` and planned `control` modules are needed before co-simulation can pass.

1. **ALU: add `PASSB` (aluOp 4'hB).** `res = b` with logical flags. MOV and LDI need it, because both set Z and N from the value they write.
2. **ALU: divide by zero must give FLAGS = V only.** Set `flags = 4'b1000` and nothing else when `op == DIV && b == 0`. Computing Z after the case (as in the shortened ALU) wrongly sets Z = 1.
3. **ALU or datapath: add a `divZero` output** (`op == DIV && b == 0`). The control unit uses it to hold `regWE` at 0, because the emulator leaves Rd unchanged.
4. **Datapath: widen `marSrc` to 3 bits** and add input 3 = port 1 data\[19:0\] (POP, RET read from the old SP) and input 4 = `pc_d` (RET loads MAR with the popped return address in the same edge as PC).
5. **Datapath: drop `rfWrSel` input 2 (imm32).** LDI now goes through the ALU so its flags are set; `rfWrSel` only needs ALU and `memOut`.
6. **Control: add a `halt` output and a HALT state** that the FSM enters from HLT or an undefined opcode in subcycle 5 and never leaves until reset. A store to `MMIO_HALT` (0xFFF02) must also halt once the bus decoder exists.

For the co-simulation testbench, add a hex output to `asm.py` (one 8-digit word per line) so the RTL can load the same program with `$readmemh`.
