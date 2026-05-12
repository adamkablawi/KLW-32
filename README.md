## THE KLW-32

KLW-32 is a hand-built 32-bit CPU emulator written in C, complete with a custom assembler (Python), a 256×192 pixel framebuffer, memory-mapped I/O, TCP networking, and a suite of assembly programs including a rotating 3D wireframe cube, two-player networked Pong, and Space Invaders. A partial Verilog implementation of the same architecture also lives in the repo.

<img width="757" height="553" alt="Screenshot 2026-05-12 at 2 04 19 PM" src="https://github.com/user-attachments/assets/41469b8a-a4a5-4e78-9f5a-abee8593d874" />
<img width="758" height="551" alt="Screenshot 2026-05-12 at 2 05 36 PM" src="https://github.com/user-attachments/assets/787669a5-3bff-4ee2-9dfa-85bc271edad9" />
<img width="754" height="549" alt="Screenshot 2026-05-12 at 2 04 51 PM" src="https://github.com/user-attachments/assets/133064b5-08d7-4642-8c47-367d60dd4c75" />

---

## Table of Contents

1. [Architecture Overview](#architecture-overview)
2. [Clock Cycle — Blue's Architecture](#clock-cycle--blues-architecture)
3. [Register File](#register-file)
4. [Flags](#flags)
5. [Memory Map](#memory-map)
6. [Memory-Mapped I/O (MMIO)](#memory-mapped-io-mmio)
7. [Instruction Set](#instruction-set)
8. [Instruction Encoding Formats](#instruction-encoding-formats)
9. [Assembler](#assembler)
10. [Applications](#applications)
    - [DVD Screensaver](#dvd-screensaver)
    - [Rotating Wireframe Cube](#rotating-wireframe-cube)
    - [TCP Pong (2-player)](#tcp-pong-2-player)
    - [Space Invaders](#space-invaders)
11. [Verilog Implementation (WIP)](#verilog-implementation-wip)
12. [Building & Running](#building--running)

---

## Architecture Overview

| Property        | Value                                      |
|-----------------|--------------------------------------------|
| Word size       | 32 bits                                    |
| Address space   | 20 bits (1 MiWord = 4 MB)                  |
| RAM             | 0x00000 – 0xDFFFF (917,504 words, ≈ 3.5 MB)|
| VRAM            | 0xE0000 – 0xEBFFF (256 × 192 pixels, ARGB8888) |
| MMIO            | 0xFFF00 – 0xFFFFF                          |
| Registers       | 16 × 32-bit general-purpose (R0–R15)       |
| Stack pointer   | R15 (alias `SP`)                           |
| Flags           | 4-bit: Z (zero), N (negative), C (carry), V (overflow) |
| Display         | 256 × 192, rendered 3× scaled via SDL2     |
| Threading       | CPU on its own POSIX thread; SDL event loop on main |

All RAM is stack-allocated in the host process (no heap). The address space is deliberately capped at 2²⁰ words rather than 2³² to keep host memory usage tractable while still providing a useful address range.

---

## Clock Cycle — Blue's Architecture

Each instruction executes over an **8-subcycle clock** (subcycles 0–7). This is an adaptation of "Blue's Architecture" — a fetch/execute pipeline that keeps the datapath state machine simple and predictable.

```
Subcycle 0  — idle / pipeline rest
Subcycle 1  — PC increments (PC++)
Subcycle 2  — MBR cleared
Subcycle 3  — MBR ← RAM[MAR]   (instruction fetch from memory)
Subcycle 4  — IR ← MBR          (load instruction into instruction register)
Subcycle 5  — execute (first execution slot)
Subcycle 6  — idle (reserved)
Subcycle 7  — execute (second slot) + MAR ← PC (set up next fetch)
```

The full fetch sequence is: `PC → MAR → RAM → MBR → IR`. Most instructions do their work on subcycle 5; jumps and stack ops use subcycle 7 because they need to set MAR to the new PC before the next fetch begins.

---

## Register File

| Register | Alias | Convention                          |
|----------|-------|-------------------------------------|
| R0       | —     | Conventionally pinned to 0 by the programmer (not hardware-enforced) |
| R1–R3    | —     | Arguments / return values           |
| R4–R10   | —     | Caller-saved scratch                |
| R11–R12  | —     | Callee-saved (subroutines must preserve) |
| R13–R14  | —     | Internal helper scratch             |
| R15      | SP    | Stack pointer (grows downward)      |

The stack pointer starts at `0x80000` and grows toward lower addresses. `PUSH` decrements SP before writing; `POP` reads then increments.

---

## Flags

The `FLAGS` register is 32 bits wide; only the bottom 4 bits are meaningful.

| Bit | Name | Set when…                                                        |
|-----|------|------------------------------------------------------------------|
| 0   | Z    | Result is zero                                                   |
| 1   | N    | Result bit 31 is set (negative in two's complement)              |
| 2   | C    | Unsigned carry/borrow                                            |
| 3   | V    | Signed overflow; also set on divide-by-zero                      |

Conditional jumps interpret flags as follows:

- `JEQ` — Z set
- `JNE` — Z clear
- `JLT` — N ≠ V (signed less-than)
- `JGE` — N = V (signed greater-than-or-equal)

---

## Memory Map

```
Address          Region         Size                Notes
─────────────────────────────────────────────────────────────────────
0x00000          RAM (main)     0xE0000 words       Code + data + stack
                                ≈ 3.5 MiB

0xE0000          VRAM           0xC000 words        256 × 192 pixels
0xEBFFF                         49,152 words        ARGB8888 per word

0xEC000          unmapped gap   —                   Reads → 0, writes discarded

0xFFF00          MMIO           —                   See table below
0xFFFFF          (end of space)
```

---

## Memory-Mapped I/O (MMIO)

All hardware interaction goes through memory reads and writes to the MMIO region. There is no special I/O instruction — `LDA` and `STA` to these addresses do the work.

| Address   | Name           | Read                              | Write                        |
|-----------|----------------|-----------------------------------|------------------------------|
| 0xFFF00   | TTY_OUT        | Returns 0                         | Prints low byte as ASCII     |
| 0xFFF01   | TTY_IN         | Reads one char from stdin         | —                            |
| 0xFFF02   | HALT           | Returns 0                         | Stops the CPU                |
| 0xFFF03   | VSYNC          | 1 if frame pending, else 0        | Signals a new frame to SDL   |
| 0xFFF04   | MOUSE_X        | Current mouse X (native coords)   | —                            |
| 0xFFF05   | MOUSE_Y        | Current mouse Y                   | —                            |
| 0xFFF06   | MOUSE_BTN      | Bit 0 = left, bit 1 = right       | —                            |
| 0xFFF07   | KEYS           | Bitmask of held keys              | —                            |
| 0xFFF08   | KEY_PRESS      | Bitmask of keys pressed this read (clears on read) | — |
| 0xFFF09   | NET_TX         | —                                 | Sends 32-bit word over TCP   |
| 0xFFF0A   | NET_RX         | Most-recently received 32-bit word | —                           |
| 0xFFF0B   | NET_STATUS     | 1 if peer connected, else 0       | —                            |
| 0xFFF0C   | NET_ROLE       | 0 = host/left, 1 = join/right     | —                            |

**Key bitmask (MMIO_KEYS / MMIO_KEY_PRESS):**

| Bit | Key         |
|-----|-------------|
| 0   | Up arrow    |
| 1   | Down arrow  |
| 2   | Left arrow  |
| 3   | Right arrow |
| 4   | Space       |
| 5   | W           |
| 6   | A           |
| 7   | S           |
| 8   | D           |

The `KEY_PRESS` register is a latch: reading it returns which keys were pressed since the last read and then clears the latch. This lets you detect single key-press events rather than held state.

**VSYNC pattern used in all programs:**
```asm
STA  R0, MMIO_VSYNC     ; signal frame ready
wait_vsync:
    LDA  R6, MMIO_VSYNC
    CMPI R6, 0
    JNE  wait_vsync      ; spin until SDL has consumed it
```

---

## Instruction Set

The ISA has 40+ instructions across several functional groups.

### Data Movement

| Mnemonic          | Encoding            | Operation                         |
|-------------------|---------------------|-----------------------------------|
| `MOV  Rd, Rs`     | reg-reg             | Rd ← Rs                           |
| `LDI  Rd, imm12`  | reg + 12-bit signed | Rd ← sign_extend(imm12)           |
| `LDA  Rd, addr`   | reg + 20-bit addr   | Rd ← RAM[addr]                    |
| `STA  Rs, addr`   | reg + 20-bit addr   | RAM[addr] ← Rs                    |
| `LDX  Rd, Rb, Ri` | three registers     | Rd ← RAM[Rb + Ri]                 |
| `STX  Rs, Rb, Ri` | three registers     | RAM[Rb + Ri] ← Rs                 |
| `PUSH Rs`         | single register     | R15--; RAM[R15] ← Rs              |
| `POP  Rd`         | single register     | Rd ← RAM[R15]; R15++              |

### Arithmetic (register-memory)

| Mnemonic        | Operation                    |
|-----------------|------------------------------|
| `ADD  Rd, addr` | Rd ← Rd + RAM[addr]          |
| `SUB  Rd, addr` | Rd ← Rd − RAM[addr]          |
| `MUL  Rd, addr` | Rd ← Rd × RAM[addr]          |
| `DIV  Rd, addr` | Rd ← Rd ÷ RAM[addr] (unsigned; div-by-zero sets V) |
| `CMP  Rd, addr` | flags only, result discarded |

### Arithmetic (register-register)

Same mnemonics as above; the assembler automatically picks the register-register opcode when the second operand is a register name. `ADD Rd, Rs`, `SUB Rd, Rs`, `MUL Rd, Rs`, `DIV Rd, Rs`, `CMP Rd, Rs`, `AND Rd, Rs`, `IOR Rd, Rs`, `XOR Rd, Rs`.

### Arithmetic (register-immediate, 12-bit signed)

`ADDI Rd, imm12`, `SUBI Rd, imm12`, `CMPI Rd, imm12`

### Bitwise & Shifts

| Mnemonic        | Operation               |
|-----------------|-------------------------|
| `AND  Rd, …`    | Rd ← Rd & operand       |
| `IOR  Rd, …`    | Rd ← Rd \| operand      |
| `XOR  Rd, …`    | Rd ← Rd ^ operand       |
| `NOT  Rd`       | Rd ← ~Rd                |
| `SHL  Rd, n`    | Rd ← Rd << n (logical)  |
| `SHR  Rd, n`    | Rd ← Rd >> n (logical)  |
| `ASR  Rd, n`    | Rd ← Rd >> n (arithmetic, sign-extends) |

### Control Flow

| Mnemonic       | Condition           |
|----------------|---------------------|
| `JMP  addr`    | unconditional       |
| `JEQ  addr`    | Z = 1               |
| `JNE  addr`    | Z = 0               |
| `JLT  addr`    | N ≠ V (signed <)    |
| `JGE  addr`    | N = V (signed ≥)    |
| `CALL addr`    | push PC, jump       |
| `RET`          | pop PC, jump        |

### Special

| Mnemonic | Effect                  |
|----------|-------------------------|
| `NOP`    | No operation            |
| `HLT`    | Halt the machine        |

---

## Instruction Encoding Formats

All instructions are one 32-bit word. The opcode always occupies bits [31:24].

```
Format M-arith (mem operand):  [opcode:8][rd:4][addr:20]
Format R-R     (two regs):     [opcode:8][rd:4][rs:4][unused:16]
Format R-IMM   (immediate):    [opcode:8][rd:4][unused:8][imm12:12]
Format SHIFT:                  [opcode:8][rd:4][unused:15][shamt:5]
Format LDX/STX (indexed):      [opcode:8][rd:4][rb:4][ri:4][unused:12]
Format JUMP:                   [opcode:8][addr:24  →  masked to 20 bits]
Format R-only  (push/pop/not): [opcode:8][rd:4][unused:20]
Format NOP/HLT/RET:            [opcode:8][unused:24]
```

---

## Assembler

`asm.py` is a two-pass assembler that converts `.asm` source into a C header (`program.h`) for direct inclusion in the emulator.

**Usage:**
```bash
python3 asm.py <input.asm> program.h
cc main.c -o emu $(pkg-config --cflags --libs sdl2) -lpthread
./emu
```

**Directives:**

| Directive         | Effect                                      |
|-------------------|---------------------------------------------|
| `.word <val>`     | Emit one 32-bit word (literal or label ref) |
| `.fill <n>, <v>`  | Emit `n` copies of value `v`               |

**Labels:** Any `name:` token before a mnemonic defines a label resolved to that word's address. Labels can be used as memory addresses, jump targets, or immediate values.

**Predefined symbols** include all MMIO addresses (`MMIO_TTY_OUT`, `MMIO_VSYNC`, etc.), `VRAM_BASE` (0xE0000), `VRAM_END` (0xEC000), and `SP` (15).

**Smart opcode selection:** The assembler automatically chooses between the register-memory and register-register opcode variants based on whether the second operand is a register name. `ADD R1, R2` → opcode 0x20; `ADD R1, my_var` → opcode 0x02.

**Output:** A `uint32_t program[]` array with one entry per word, annotated with the source line and address as a comment. Included directly by `main.c` via `#include "program.h"`.

---

## Applications

### DVD Screensaver

`executables/dvd.asm` — the classic bouncing logo.

A 10×10 white rectangle bounces around the 256×192 screen. On each frame the position is updated, wall collisions flip `dx` or `dy`, the framebuffer is cleared, the rectangle redrawn, VSYNC signalled, and the loop repeats. A minimal program demonstrating the basic framebuffer loop.

**Controls:** None. Press window close to quit.

---

### Rotating Wireframe Cube

`executables/cube.asm` — 3D rendering in assembly without floating point.

The cube renders 8 vertices and 12 edges using:

- **Fixed-point arithmetic** — all values scaled by 256 (i.e., 256 represents 1.0). The sine/cosine table stores `round(sin(2π·i/256) × 256)` for i in 0..255, giving 8-bit fractional precision with integer ops only. Cosine is implemented as a 64-entry phase offset into the same table.

- **Rotation matrices** — separate Y-axis and X-axis rotation passes, each doing:
  ```
  new_x = (x·cos + z·sin) >> 8
  new_z = (z·cos − x·sin) >> 8
  ```
  All multiplies are integer; the `>> 8` arithmetic shift strips the fixed-point scale.

- **Perspective projection** — a pinhole camera with focal length `d = 1024`:
  ```
  sx = (x * 256) / (z + d) + 128
  sy = (y * 256) / (z + d) + 96
  ```
  Because the ISA only has unsigned division, negative numerators are handled in software: negate the operand, divide, then negate the result if the original was negative.

- **Bresenham's line algorithm** — draws each of the 12 edges pixel-by-pixel. The implementation manages `dx`, `dy`, step directions `sx`/`sy`, and the error accumulator `err` entirely in registers, with clipped `put_pixel` calls that bounds-check before writing to VRAM.

- **Callee-saved register discipline** — R11–R12 are preserved across all `CALL`s so the vertex and edge loop counters survive through nested subroutine chains.

The rotation angles are stored in RAM and incremented by 2° (Y) and 1° (X) per frame.

**Controls:** None — runs continuously.

---

### TCP Pong (2-player)

`executables/pong_connect.asm` — networked Pong over raw TCP.

Two instances of the emulator connect over TCP, each running the same binary. The network role (host = left blue paddle, join = right red paddle) is read from `MMIO_NET_ROLE` at startup.

**Launch:**
```bash
./emu --listen 9000           # host, left (blue) paddle
./emu --connect <ip> 9000     # join, right (red) paddle
```

**Design:**

- Each instance controls only its local paddle and transmits its Y position to the peer via `MMIO_NET_TX` every frame. The peer's last-received value is read from `MMIO_NET_RX`. This keeps the two instances loosely synchronized without a dedicated game server.

- Ball physics runs independently on each client (both run the same deterministic physics code from the same initial state), so the game stays in sync as long as the connection is live. When the ball misses a paddle it resets to center.

- Paddle movement uses held-key state (`MMIO_KEYS`): the host uses W/S, the guest uses arrow keys. Paddles are clamped to [0, 160] to keep them on screen.

- A dedicated POSIX thread (`net_thread`) handles blocking `recv` calls so the CPU thread is never stalled on network I/O.

**Controls:** W/S (host), Up/Down arrows (guest).

---

### Space Invaders

`executables/space_invaders.asm` — a full Space Invaders clone in assembly.

24 aliens (3 rows × 8 columns) descend the screen while the player shoots them from below.

**Key implementation details:**

- **Alien storage** — each alien is represented as a single word: its VRAM base address (which encodes both X and Y position). `-1` means dead. This mirrors the "use -1 for non-existent, VRAM address for alive" design philosophy that collapses position and existence into one value.

- **Alien movement** — a tick counter (`alien_tick`) increments each frame. Every 10 frames all living aliens advance one row (256 words = one pixel row in VRAM). This gives the characteristic slow descent.

- **Alien bitmap** — each alien is an 8-row × 12-column bitmap drawn by testing bits of an 8-entry word array. The invader sprite is hardcoded as hex bitmasks (e.g., `0x3FC`, `0x6F6`, `0xFFF`).

- **Bullet system** — up to 64 simultaneous bullets, each stored as a VRAM address or `-1` if inactive. On each frame all active bullets are drawn, moved up by one row (subtract 256), and checked for collision with each alien. Collision detection computes `bullet_addr - alien_addr` and checks whether it falls within the alien's 2-row × 12-column bounding box.

- **Game state** — a single `game_state` word: 0 = active, 1 = win (all aliens dead), 2 = lose (any alien reached row 168). Win/lose fills the screen green or red; pressing Down restarts.

- **Player ship** — drawn with a 7-row variable-width bitmap (widths: 2, 4, 4, 10, 12, 12, 12) centered in each row, producing a classic triangular silhouette.

**Controls:** Left/Right arrows to move; Space to fire; Down to restart.

---

## Verilog Implementation (WIP)

`KLW-32-VLG/` contains a partial hardware implementation of the same architecture in Verilog, targeting eventual FPGA synthesis.

**Modules:**

- **`alu.v`** — combinational ALU implementing ADD, SUB, MUL, DIV (unsigned), AND, IOR, XOR, NOT, SHL, SHR, ASR with correct flag (ZNCV) generation. `ASR` uses `$signed()` for sign-extending arithmetic shift.

- **`regfile.v`** — 16 × 32-bit synchronous register file. Writes are clocked; reads are asynchronous (combinational output). All registers initialize to 0.

- **`ram.v`** — synchronous single-port RAM (1M × 32-bit words by default). Both reads and writes are registered on the positive clock edge, producing a one-cycle read latency.

- **`cpu.v`** — top-level CPU module wiring the above together. Uses the same 8-subcycle state machine as the C emulator:

  ```
  C0: ram_dtn_addr ← MAR
  C1: PC ← PC + 1
  C2: MBR ← ram_read_data
  C3: IR ← MBR
  C4: decode — set up regfile reads, ALU op, immediate operands
  C5: latch reg-reg ALU operand B; issue STA write
  C6: latch mem-ALU operand B (RAM data now valid); writeback for fast ops
  C7: writeback for mem-ALU ops; MAR ← PC
  ```

  The Verilog pipeline is slightly restructured from the C version to account for synchronous RAM latency — operand B from memory must be latched in C6 (one cycle after the address is set in C4) rather than C5.

- **`KLW-32-VLG/testing/`** — standalone testbenches for the ALU, RAM, and register file (`alu_tb.v`, `ram_tb.v`, `regfile_tb.v`) with accompanying `.vcd` waveform dumps.

**Status:** The ALU, regfile, and RAM modules are complete and tested. The CPU state machine handles the core arithmetic, logic, load/store, and branch instructions. PUSH/POP, CALL/RET, LDX/STX, and MMIO are not yet implemented in Verilog.

---

## Building & Running

**Dependencies:** SDL2, a C compiler (cc/clang/gcc), Python 3, pthreads.

```bash
# Assemble a program:
python3 asm.py executables/cube.asm program.h

# Build the emulator:
cc main.c -o emu $(pkg-config --cflags --libs sdl2) -lpthread

# Run:
./emu

# Networked Pong (two terminals / machines):
./emu --listen 9000
./emu --connect 127.0.0.1 9000
```

The window renders at 768×576 (3× native resolution). The CPU runs on its own thread; the main thread drives the SDL event loop and blits VRAM to the screen whenever the CPU signals a completed frame via VSYNC.
