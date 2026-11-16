## THE KLW-32

KLW-32 is a hand-built 32-bit CPU architecture with two implementations: a **C emulator** that runs today, and a **SystemVerilog** version of the same CPU written for hardware. A custom Python assembler targets both. Demo programs include a rotating 3D wireframe cube, two-player networked Pong and Space Invaders.

<img width="757" height="553" alt="Screenshot 2026-05-12 at 2 04 19 PM" src="https://github.com/user-attachments/assets/41469b8a-a4a5-4e78-9f5a-abee8593d874" />
<img width="758" height="551" alt="Screenshot 2026-05-12 at 2 05 36 PM" src="https://github.com/user-attachments/assets/787669a5-3bff-4ee2-9dfa-85bc271edad9" />
<img width="754" height="549" alt="Screenshot 2026-05-12 at 2 04 51 PM" src="https://github.com/user-attachments/assets/133064b5-08d7-4642-8c47-367d60dd4c75" />

|                | C Emulator ([emulator/](emulator/))          | SystemVerilog ([sv/](sv/))              |
|----------------|----------------------------------------------|-----------------------------------------|
| Display        | **256 × 192**, ARGB8888, shown 3× (768 × 576) via SDL2 | **800 × 600 VGA** (planned)   |
| RAM            | 896K words (3.5 MB)                          | 4K words (16 KB) of block RAM, sized for a Spartan-7 |
| Status         | Complete: graphics, input, networking        | CPU core complete; display and I/O in progress |
| Program input  | `program.h`, compiled into the binary        | `program.hex`, loaded with `$readmemh`  |

---

## Architecture

| Property      | Value                                                        |
|---------------|--------------------------------------------------------------|
| Word size     | 32 bits, word-addressed                                      |
| Address space | 20 bits (1M words)                                           |
| Registers     | 16 × 32-bit (R0–R15); R15 is the stack pointer; it starts at the top of RAM and grows down |
| Flags         | Z (zero), N (negative), C (carry), V (overflow; also set on divide-by-zero) |
| ISA           | 40 single-word instructions, opcode in bits [31:24]          |
| Clock         | 8 subcycles per instruction (fetch: `PC → MAR → RAM → MBR → IR`, then execute) |

**Instruction groups:** data movement (`MOV LDI LDA STA LDX STX PUSH POP`), arithmetic and logic in memory, register and 12-bit immediate forms (`ADD SUB MUL DIV CMP AND IOR XOR ADDI SUBI CMPI`), shifts (`NOT SHL SHR ASR`), control flow (`JMP JEQ JNE JLT JGE CALL RET`), and `NOP`/`HLT`. Full encodings, flag effects and per-subcycle control signals are in the [Instruction Decode Manual](KLW-32%20Instruction%20Decode%20Manual.md).

**Emulator memory map:**

| Address           | Region | Notes                                         |
|-------------------|--------|-----------------------------------------------|
| `0x00000–0xDFFFF` | RAM    | Code, data, stack                             |
| `0xE0000–0xEBFFF` | VRAM   | 256 × 192 pixels, one ARGB8888 word per pixel |
| `0xFFF00–0xFFF0C` | MMIO   | TTY, halt, VSYNC, mouse, keyboard, TCP networking |

All I/O goes through ordinary `LDA`/`STA` to MMIO addresses. Programs write `MMIO_VSYNC` to present a frame, then spin until the host has drawn it. The full MMIO register list is in [emulator/main.h](emulator/main.h).

---

## C Emulator

[emulator/main.c](emulator/main.c) models the CPU subcycle by subcycle.

- **Display:** a 256 × 192 framebuffer in VRAM, uploaded to an SDL2 texture on each VSYNC and scaled 3× to a 768 × 576 window.
- **Threads:** the CPU runs on its own POSIX thread; the main thread runs the SDL event loop; a network thread handles blocking `recv` calls.
- **Input:** mouse position and buttons, a held-key bitmask, and a key-press latch that clears on read (arrows, Space, WASD).
- **Networking:** `--listen <port>` / `--connect <ip> <port>` opens a raw TCP link, exposed to programs as 32-bit words through `NET_TX`/`NET_RX`.

## SystemVerilog Implementation

[sv/](sv/) is a multi-cycle RTL version of the same CPU, with the same opcodes and encodings as the emulator. All 40 instructions are implemented in the core. Memory-mapped I/O and video are not built yet; the planned display is **800 × 600 VGA**.

The hardware memory map is smaller so it fits in a Spartan-7's block RAM. RAM is 4K words, which uses 4 RAMB36 blocks and fits every part down to the XC7S6. The largest demo is 649 words. VRAM and MMIO keep the emulator's addresses, so the same programs run on both. Anything outside RAM reads 0 and ignores writes.

| Address           | Region | Notes                                              |
|-------------------|--------|----------------------------------------------------|
| `0x00000–0x00FFF` | RAM    | 4K words: code, data, stack. SP resets to `0x01000` |
| `0x01000–0xDFFFF` | —      | Unmapped                                           |
| `0xE0000–0xEBFFF` | VRAM   | Reserved for the VGA framebuffer (not built yet)   |
| `0xFFF00–0xFFFFF` | MMIO   | Reserved (not built yet)                           |

RAM size is set by the `RAM_AW` parameter on `cpu` (RAM = 2^RAM_AW words). The SP reset value follows it automatically.

| File | Contents |
|------|----------|
| [cpu.sv](sv/cpu.sv) | `datapath` (PC, MAR, IR, flags, operand muxes), `fsm` control unit (states S0–S7 plus HLT, matching the emulator's 8 subcycles), and the `cpu` top level |
| [alu.sv](sv/alu.sv) | 12 operations (ADD, SUB, MUL, DIV, AND, IOR, XOR, NOT, SHL, SHR, ASR, PASSB) with ZNCV flags and a divide-by-zero signal |
| [regfile.sv](sv/regfile.sv) | Parameterized `register` and a 16 × 32 register file; R15 resets to the top of RAM |
| [mem.sv](sv/mem.sv) | Address decoder (`mem`) and a synchronous block RAM (`ram`) |
| [cpu_tb.sv](sv/cpu_tb.sv) | Testbench: loads `program.hex`, runs to `HLT`, prints R0–R15 and FLAGS |

Because RAM reads are synchronous, instructions with a memory operand finish in subcycles 5–7 instead of 5. Register and memory state still match the emulator at the end of every instruction.

---

## Assembler

[asm.py](asm.py) is a two-pass assembler. One run produces both outputs: `program.h` for the emulator and `program.hex` for the SystemVerilog testbench. It supports labels, `.word` and `.fill`, and predefined MMIO/VRAM symbols. It picks the register or memory form of an instruction automatically (`ADD R1, R2` vs `ADD R1, my_var`).

## Programs

| File | Description | Controls |
|------|-------------|----------|
| [dvd.asm](emulator/executables/dvd.asm) | Bouncing rectangle; the minimal framebuffer loop | — |
| [cube.asm](emulator/executables/cube.asm) | Rotating 3D wireframe cube: fixed-point sin/cos table, perspective projection, Bresenham lines | — |
| [cube_drag.asm](emulator/executables/cube_drag.asm) | Same cube, rotated by clicking and dragging | Mouse drag |
| [pong_connect.asm](emulator/executables/pong_connect.asm) | Two-player Pong over TCP; each side sends its paddle Y every frame | W/S (host), ↑/↓ (guest) |
| [space_invaders.asm](emulator/executables/space_invaders.asm) | 24 aliens, up to 64 bullets, win/lose states | ←/→, Space to fire, ↓ to restart |

---

## Building & Running

**Emulator** (requires SDL2, a C compiler, Python 3):

```bash
python3 asm.py emulator/executables/cube.asm emulator/program.h      # also writes emulator/program.hex
cc emulator/main.c -o emu $(pkg-config --cflags --libs sdl2) -lpthread
./emu

# Networked Pong, in two terminals or on two machines:
./emu --listen 9000
./emu --connect 127.0.0.1 9000
```

**SystemVerilog** (requires Icarus Verilog 12+ or Verilator 5+). The testbench reads `program.hex` from the current directory and runs until `HLT`, so use a program that halts. The graphics demos loop forever and will hit the testbench timeout.

```bash
python3 asm.py emulator/executables/program.asm program.h      # writes program.hex alongside it

# Icarus Verilog
iverilog -g2012 -o cpu_sim sv/*.sv
vvp cpu_sim

# or Verilator
verilator --binary --timing -Wno-fatal --top-module tb sv/*.sv
./obj_dir/Vtb
```

Icarus prints `sorry: ...` warnings about `unique case` and constant bit-selects. They don't affect the simulation. Output is the final value of R0–R15 and FLAGS.
