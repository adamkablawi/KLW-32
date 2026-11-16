#ifndef MAIN_H
#define MAIN_H

#include <stdint.h>
#include <stdbool.h>

#define RAM_SIZE  (1u << 20)   // 1M words
#define NUM_REGS  16           // Number of registers
#define SP        15           // R15 is the stack pointer

// Flag bits in FLAGS register (32 bit register but only bottom 4 bits matter)
#define FLAG_Z  0x1   // 0001
#define FLAG_N  0x2   // 0010
#define FLAG_C  0x4   // 0100
#define FLAG_V  0x8   // 1000

// MMIO addresses
#define MMIO_TTY_OUT    0xFFF00
#define MMIO_TTY_IN     0xFFF01
#define MMIO_HALT       0xFFF02
#define MMIO_VSYNC      0xFFF03
#define MMIO_MOUSE_X    0xFFF04
#define MMIO_MOUSE_Y    0xFFF05
#define MMIO_MOUSE_BTN  0xFFF06
#define MMIO_KEYS       0xFFF07
#define MMIO_KEY_PRESS  0xFFF08
#define MMIO_NET_TX     0xFFF09
#define MMIO_NET_RX     0xFFF0A
#define MMIO_NET_STATUS 0xFFF0B
#define MMIO_NET_ROLE   0xFFF0C

// Screen Definitions
#define SCREEN_W      256       // Pixels
#define SCREEN_H      192       // Pixels
#define VRAM_BASE     0xE0000  // Where VRAM Starts
#define VRAM_SIZE     (SCREEN_W * SCREEN_H)
#define VRAM_END      (VRAM_BASE + VRAM_SIZE)

// Opcodes
#define OP_NOP   0x00
#define OP_HLT   0x01
#define OP_ADD   0x02
#define OP_SUB   0x03
#define OP_MUL   0x04
#define OP_DIV   0x05
#define OP_AND   0x06
#define OP_IOR   0x07
#define OP_XOR   0x08
#define OP_NOT   0x09
#define OP_SHL   0x0A
#define OP_SHR   0x0B
#define OP_ASR   0x0C
#define OP_CMP   0x0D
#define OP_MOV   0x0E
#define OP_LDI   0x0F
#define OP_PUSH  0x10
#define OP_POP   0x11
#define OP_ADD_REG  0x20
#define OP_SUB_REG  0x21
#define OP_MUL_REG  0x22
#define OP_DIV_REG  0x23
#define OP_AND_REG  0x24
#define OP_IOR_REG  0x25
#define OP_XOR_REG  0x26
#define OP_CMP_REG  0x27
#define OP_ADDI  0x28
#define OP_SUBI  0x29
#define OP_CMPI  0x2A
#define OP_LDA   0x80
#define OP_STA   0x81
#define OP_LDX   0x30   // Rd = RAM[Rb + Ri]
#define OP_STX   0x31   // RAM[Rb + Ri] = Rs
#define OP_JMP   0xC0
#define OP_JEQ   0xC1
#define OP_JNE   0xC2
#define OP_JLT   0xC3
#define OP_JGE   0xC4
#define OP_CALL  0xC5
#define OP_RET   0xC6


// Machine state
extern volatile bool running;       // Machine on/not
extern volatile bool frame_pending;
extern volatile uint32_t mouse_x;
extern volatile uint32_t mouse_y;
extern volatile uint32_t mouse_btn;
extern volatile uint32_t net_rx_val;
extern volatile bool     net_connected;
extern          int      net_role;
extern uint32_t  R[NUM_REGS];       // Size 32 integer registers
extern uint32_t  PC;                // Program counter
extern uint32_t  IR;                // IR (8 bit opcode, 24 bit memaddress)
extern uint32_t  MAR;               // MAR 32 bit memory address
extern uint32_t  MBR;               // MAR 32 bit memory address buffer
extern uint32_t  FLAGS;             // Flag Register (only bottom 4 bits matter)
extern uint32_t  RAM[RAM_SIZE];     // Random access memory of size 1M
extern uint32_t  VRAM[VRAM_SIZE];   // Video RAM of size 256 x 192

// Core
void     clock_cycle(void);
void     process_subcycle(uint8_t subcycle);
void     execute(uint8_t subcycle);
uint32_t mem_read(uint32_t addr);
void     mem_write(uint32_t addr, uint32_t value);
void     load_program(uint32_t *program, size_t length);
void     dump_registers(void);

#endif

/*
Address          Region          Size              Backing storage      Notes
─────────────────────────────────────────────────────────────────────────────────────────────
0x00000          ┌─────────────┐
                 │             │
                 │   RAM       │ 0xE0000 words    RAM[0..0xDFFFF]      Code + data + stack
                 │   (main)    │ = 917,504        (1M-word array,
                 │             │   words           but only first
                 │             │ ≈ 3.5 MiB         0xE0000 indices
                 │             │   of host RAM     are reachable
                 │             │                   here)
0xDFFFF          └─────────────┘

0xE0000          ┌─────────────┐
                 │   VRAM      │ 0xC000 words     VRAM[0..0xBFFF]      256 × 192 pixels,
                 │  (256×192)  │ = 49,152          (separate array)     ARGB8888 per word
0xEBFFF          └─────────────┘

0xEC000          ┌─────────────┐
                 │   unmapped  │ 0x13F00 words    none                 reads → 0,
                 │   gap       │ ≈ 81,664                              writes → discarded
0xFFEFF          └─────────────┘

0xFFF00          ┌─────────────┐  TTY_OUT
0xFFF01          │             │  TTY_IN
0xFFF02          │   MMIO      │  HALT
0xFFF03          │  registers  │  VSYNC
0xFFF04          │             │  MOUSE_X
0xFFF05          │             │  MOUSE_Y
0xFFF06          │             │  MOUSE_BTN
0xFFF07          │             │  KEYS
0xFFF08          │             │  KEY_PRESS
0xFFF09          └─────────────┘  (rest of MMIO range unused, reads → 0)
   ⋮
0xFFFFF          end of 20-bit address space
*/