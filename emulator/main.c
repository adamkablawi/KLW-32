#include <SDL2/SDL.h>
#include <stdint.h>
#include <stdio.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include "main.h"
#include "program.h"
#include <pthread.h>

volatile  bool running;       // Machine on/not
volatile  bool frame_pending; // Set by CPU, cleared by renderer (VSYNC)
volatile  uint32_t mouse_x;   // Mouse x position for MMI
volatile  uint32_t mouse_y;   // Mouse y position for MMI
volatile  uint32_t mouse_btn; // Mouse R/L position for MMI
volatile  uint32_t key_state; // Keys held
volatile  uint32_t key_press; // Keys pressed
volatile  uint32_t net_rx_val   = 0;
volatile  bool     net_connected = false;
          int      net_role      = 0;   // 0=host/left, 1=join/right
static    int      net_sock      = -1;
uint32_t  R[NUM_REGS];       // Size 32 integer registers
uint32_t  PC;                // Program counter
uint32_t  IR;                // IR (8 bit opcode + 24 bits operands; layout depends on instruction format)
uint32_t  MAR;               // MAR 32 bit memory address
uint32_t  MBR;               // MAR 32 bit memory address buffer
uint32_t  FLAGS;             // Flag Register (only bottom 4 bits matter)
uint32_t  RAM[RAM_SIZE];     // Random access memory of size 1M
uint32_t  VRAM[VRAM_SIZE];   // Video RAM of size 256 x 192 pixels

void set_flags_logical(uint32_t result) {
    FLAGS = 0;
    if (result == 0) FLAGS |= FLAG_Z;
    if (result & 0x80000000) FLAGS |= FLAG_N;
}

void set_flags_add(uint32_t a, uint32_t b, uint32_t result) {
    set_flags_logical(result);
    if (result < a) FLAGS |= FLAG_C;
    if (((~(a ^ b)) & (a ^ result)) & 0x80000000) FLAGS |= FLAG_V;
}

void set_flags_sub(uint32_t a, uint32_t b, uint32_t result) {
    set_flags_logical(result);
    if (a < b) FLAGS |= FLAG_C;
    if (((a ^ b) & (a ^ result)) & 0x80000000) FLAGS |= FLAG_V;
}

uint32_t mem_read(uint32_t addr) {
    addr &= 0x000FFFFF;   // mask to 20 bits, just in case
    // VRAM range
    if (VRAM_BASE <= addr && addr < VRAM_END) {
        return VRAM[addr - VRAM_BASE];
    }
    // MMIO range
    if (MMIO_TTY_OUT <= addr) {
        switch (addr) {
            case MMIO_TTY_IN:
                return (uint32_t)getchar();
            case MMIO_TTY_OUT:
                return 0;   // reading from output port returns 0
            case MMIO_HALT:
                return 0;   // reading from halt port returns 0
            case MMIO_VSYNC:
                return frame_pending ? 1 : 0;   // reading from halt port returns 0
            case MMIO_MOUSE_X:   
                return mouse_x;
            case MMIO_MOUSE_Y:   
                return mouse_y;
            case MMIO_MOUSE_BTN: 
                return mouse_btn;
            case MMIO_KEYS:
                return key_state;
            case MMIO_KEY_PRESS: {
                uint32_t val = key_press;
                key_press = 0;          // ← THE KEY POINT: reading clears
                return val;
            }
            case MMIO_NET_RX:
                return net_rx_val;
            case MMIO_NET_STATUS:
                return net_connected ? 1 : 0;
            case MMIO_NET_ROLE:
                return (uint32_t)net_role;
            default:
                return 0;   // unmapped MMIO address
        }
    }
    // Normal RAM (1M)
    if (addr < VRAM_BASE) {  
        return RAM[addr];
    }
    // In case reads from non-CPU address
    return 0;
}

void mem_write(uint32_t addr, uint32_t value) {
    addr &= 0x000FFFFF;   // mask to 20 bits, just in case
    // VRAM range
    if (VRAM_BASE <= addr && addr < VRAM_END) {
        VRAM[addr - VRAM_BASE] = value;
        return;
    }
    // MMIO range
    if (MMIO_TTY_OUT <= addr) {
        switch (addr) {
            case MMIO_TTY_IN:
                return;
            case MMIO_TTY_OUT:
                putchar((int)(value & 0xFF));
                fflush(stdout);
                return;
            case MMIO_HALT:
                running = false;
                return;
            case MMIO_VSYNC:
                frame_pending = true;
                return;
            case MMIO_NET_TX:
                if (net_connected && net_sock >= 0) {
                    uint32_t v = value;
                    send(net_sock, &v, sizeof(v), 0);
                }
                return;
            default:
                return;
        }
    }
    // Normal RAM (1M)
    if (addr < VRAM_BASE) {  
        RAM[addr] = value;
        return;
    }
}

void do_NOP(uint8_t subcycle) {
    if (subcycle == 7) MAR = PC;
}

void do_HLT(uint8_t subcycle) {
    if (subcycle == 5) running = false;
    else if (subcycle == 7) MAR = PC;
}

void do_ADD(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) 
{
    if (subcycle == 5) {
        uint32_t a = R[register_address];
        uint32_t b = mem_read(memory_address);
        uint32_t result = a + b;
        R[register_address] = result;
        // Set flags
        set_flags_add(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_SUB(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) 
{
    if (subcycle == 5) {
        uint32_t a = R[register_address];
        uint32_t b = mem_read(memory_address);
        uint32_t result = a - b;
        R[register_address] = result;
        // Set flags
        set_flags_sub(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_MUL(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) 
{
    if (subcycle == 5) {
        uint32_t a = R[register_address];
        uint32_t b = mem_read(memory_address);
        uint32_t result = a * b;
        R[register_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_DIV(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) 
{
    if (subcycle == 5) {
        uint32_t a = R[register_address];
        uint32_t b = mem_read(memory_address);
        if (b == 0) {
            // Divide by zero: set V flag, leave destination unchanged
            FLAGS = FLAG_V;
        } else {
            uint32_t result = a / b;
            R[register_address] = result;
            set_flags_logical(result);
        }
    } else if (subcycle == 7) MAR = PC;
}

void do_XOR(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) 
{
    if (subcycle == 5)  {
        uint32_t a = R[register_address];
        uint32_t b = mem_read(memory_address);
        uint32_t result = a ^ b;
        R[register_address] = result;
        set_flags_logical(result);
    }
    else if (subcycle == 7) MAR = PC;
}

void do_AND(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) 
{
    if (subcycle == 5)  {
        uint32_t a = R[register_address];
        uint32_t b = mem_read(memory_address);
        uint32_t result = a & b;
        R[register_address] = result;
        set_flags_logical(result);
    }
    else if (subcycle == 7) MAR = PC;
}

void do_IOR(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) 
{
    if (subcycle == 5)  {
        uint32_t a = R[register_address];
        uint32_t b = mem_read(memory_address);
        uint32_t result = a | b;
        R[register_address] = result;
        set_flags_logical(result);
    }
    else if (subcycle == 7) MAR = PC;
}

void do_NOT(uint8_t subcycle, uint8_t register_address) 
{
    if (subcycle == 5) {
        uint32_t result = ~R[register_address];
        R[register_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_SHL(uint8_t subcycle, uint8_t register_address, uint8_t count) {
    if (subcycle == 5) {
        uint32_t result = R[register_address] << (count & 0x1F);
        R[register_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_SHR(uint8_t subcycle, uint8_t register_address, uint8_t count) {
    if (subcycle == 5) {
        uint32_t result = R[register_address] >> (count & 0x1F);
        R[register_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_ASR(uint8_t subcycle, uint8_t register_address, uint8_t count) {
    if (subcycle == 5) {
        // Cast to int32_t so >> sign-extends instead of zero-filling
        uint32_t result = (uint32_t)((int32_t)R[register_address] >> (count & 0x1F));
        R[register_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_CMP(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) {
    if (subcycle == 5) {
        uint32_t a = R[register_address];
        uint32_t b = mem_read(memory_address);
        uint32_t result = a - b;
        // Note: result is NOT stored back. Only flags update.
        set_flags_sub(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_MOV(uint8_t subcycle, uint8_t rd, uint8_t rs) {
    if (subcycle == 5) {
        R[rd] = R[rs];
        set_flags_logical(R[rd]);
    } else if (subcycle == 7) MAR = PC;
}

void do_LDI(uint8_t subcycle, uint8_t register_address, uint16_t immediate) {
    if (subcycle == 5) {
        int32_t signed_imm = (int32_t)((immediate & 0x800) ? (immediate | 0xFFFFF000) : immediate);
        R[register_address] = (uint32_t)signed_imm;
        set_flags_logical(R[register_address]);
    } else if (subcycle == 7) MAR = PC;
}

void do_PUSH(uint8_t subcycle, uint8_t register_address) {
    if (subcycle == 5) {
        R[SP] = R[SP] - 1;                   // decrement stack pointer
        mem_write(R[SP], R[register_address]); // store value at new top
    } else if (subcycle == 7) MAR = PC;
}

void do_POP(uint8_t subcycle, uint8_t register_address) {
    if (subcycle == 5) {
        R[register_address] = mem_read(R[SP]); // load from current top
        R[SP] = R[SP] + 1;                     // increment stack pointer
    } else if (subcycle == 7) MAR = PC;
}

void do_ADD_REG(uint8_t subcycle, uint8_t register1_address, 
    uint8_t register2_address) {
    if (subcycle == 5) {
        uint32_t a = R[register1_address];
        uint32_t b = R[register2_address];
        uint32_t result = a + b;
        R[register1_address] = result;
        set_flags_add(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_SUB_REG(uint8_t subcycle, uint8_t register1_address, 
    uint8_t register2_address) {
    if (subcycle == 5) {
        uint32_t a = R[register1_address];
        uint32_t b = R[register2_address];
        uint32_t result = a - b;
        R[register1_address] = result;
        // Set flags
        set_flags_sub(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_MUL_REG(uint8_t subcycle, uint8_t register1_address, 
    uint8_t register2_address) {
    if (subcycle == 5) {
        uint32_t result = R[register1_address] * R[register2_address];
        R[register1_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_DIV_REG(uint8_t subcycle, uint8_t register1_address, uint8_t register2_address) {
    if (subcycle == 5) {
        if (R[register2_address] == 0) {
            FLAGS = FLAG_V;
        } else {
            uint32_t result = R[register1_address] / R[register2_address];
            R[register1_address] = result;
            set_flags_logical(result);
        }
    } else if (subcycle == 7) MAR = PC;
}

void do_AND_REG(uint8_t subcycle, uint8_t register1_address, uint8_t register2_address) {
    if (subcycle == 5) {
        uint32_t result = R[register1_address] & R[register2_address];
        R[register1_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_IOR_REG(uint8_t subcycle, uint8_t register1_address, uint8_t register2_address) {
    if (subcycle == 5) {
        uint32_t result = R[register1_address] | R[register2_address];
        R[register1_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_XOR_REG(uint8_t subcycle, uint8_t register1_address, uint8_t register2_address) {
    if (subcycle == 5) {
        uint32_t result = R[register1_address] ^ R[register2_address];
        R[register1_address] = result;
        set_flags_logical(result);
    } else if (subcycle == 7) MAR = PC;
}

void do_CMP_REG(uint8_t subcycle, uint8_t register1_address, uint8_t register2_address) {
    if (subcycle == 5) {
        uint32_t a = R[register1_address];
        uint32_t b = R[register2_address];
        uint32_t result = a - b;
        // Don't store result — just set flags
        set_flags_sub(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_ADDI(uint8_t subcycle, uint8_t register1_address, uint32_t immediate) {
    if (subcycle == 5) {
        uint32_t a = R[register1_address];
        uint32_t b = immediate;
        uint32_t result = a + b;
        R[register1_address] = result;
        set_flags_add(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_SUBI(uint8_t subcycle, uint8_t register1_address, uint32_t immediate) {
    if (subcycle == 5) {
        uint32_t a = R[register1_address];
        uint32_t b = immediate;
        uint32_t result = a - b;
        R[register1_address] = result;
        // Set flags
        set_flags_sub(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_CMPI(uint8_t subcycle, uint8_t register1_address, uint32_t immediate) {
    if (subcycle == 5) {
        uint32_t a = R[register1_address];
        uint32_t b = immediate;
        uint32_t result = a - b;
        // Don't store result — just set flags
        set_flags_sub(a, b, result);
    } else if (subcycle == 7) MAR = PC;
}

void do_LDA(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) {
    if (subcycle == 5) R[register_address] = mem_read(memory_address);
    else if (subcycle == 7) MAR = PC;
}

void do_STA(uint8_t subcycle, uint32_t memory_address, uint8_t register_address) {
    if (subcycle == 5) mem_write(memory_address, R[register_address]);
    else if (subcycle == 7) MAR = PC;
}

void do_LDX(uint8_t subcycle, uint8_t rd, uint8_t rb, uint8_t ri) {
    if (subcycle == 5) {
        uint32_t addr = R[rb] + R[ri];
        R[rd] = mem_read(addr);
    } else if (subcycle == 7) MAR = PC;
}

void do_STX(uint8_t subcycle, uint8_t rs, uint8_t rb, uint8_t ri) {
    if (subcycle == 5) {
        uint32_t addr = R[rb] + R[ri];
        mem_write(addr, R[rs]);
    } else if (subcycle == 7) MAR = PC;
}

void do_JMP(uint8_t subcycle, uint32_t memory_address) {
    if (subcycle == 7) {
        PC = memory_address & 0x000FFFFF;
        MAR = PC;
    }
}

void do_JEQ(uint8_t subcycle, uint32_t memory_address) {
    if (subcycle == 7) {
        if (FLAGS & FLAG_Z) PC = memory_address & 0x000FFFFF;
        MAR = PC;
    }
}

void do_JNE(uint8_t subcycle, uint32_t memory_address) {
    if (subcycle == 7) {
        if (!(FLAGS & FLAG_Z)) PC = memory_address & 0x000FFFFF;
        MAR = PC;
    }
}

void do_JLT(uint8_t subcycle, uint32_t memory_address) {
    if (subcycle == 7) {
        bool n = FLAGS & FLAG_N;
        bool v = FLAGS & FLAG_V;
        if (n != v) PC = memory_address & 0x000FFFFF;
        MAR = PC;
    }
}

void do_JGE(uint8_t subcycle, uint32_t memory_address) {
    if (subcycle == 7) {
        bool n = FLAGS & FLAG_N;
        bool v = FLAGS & FLAG_V;
        if (n == v) PC = memory_address & 0x000FFFFF;
        MAR = PC;
    }
}

void do_CALL(uint8_t subcycle, uint32_t memory_address) {
    if (subcycle == 7) {
        R[SP] = R[SP] - 1;
        mem_write(R[SP], PC);
        PC = memory_address & 0x000FFFFF;
        MAR = PC;
    }
}

void do_RET(uint8_t subcycle) {
    if (subcycle == 7) {
        PC = mem_read(R[SP]) & 0x000FFFFF;
        R[SP] = R[SP] + 1;
        MAR = PC;
    }
}

/*
So the full fetch sequence is:
PC → MAR → RAM → MBR → IR
The PC tells you where to look, 
MAR holds that address to actually perform the read, 
the data comes back into MBR, and then gets copied into IR.
*/

void process_subcycle(uint8_t subcycle) {
    switch (subcycle) {
    case 0: break;
    case 1: PC++; break;
    case 2: MBR = 0; break;
    case 3: IR = 0; MBR = mem_read(MAR); break;
    case 4: IR = MBR; break;
    case 5: execute(subcycle); break;
    case 6: break; // No instructions exec on cycle 6
    case 7: execute(subcycle); break;
    }
}

void execute(uint8_t subcycle) {
    uint8_t opcode = (uint8_t)((IR >> 24) & 0xFF);
    
    switch (opcode) {
    case OP_NOP:
        do_NOP(subcycle);
        break;
    case OP_HLT:
        do_HLT(subcycle);
        break;
    case OP_RET:
        do_RET(subcycle);
        break;
    
    // ===== Format M-arith: [opcode:8][rd:4][addr:20] =====
    // arithmetic / logic with a memory operand

    case OP_ADD: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;   // 20 bits ~1M available!
        do_ADD(subcycle, addr, rd);
        break;
    }
    case OP_SUB: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_SUB(subcycle, addr, rd);
        break;
    }
    case OP_MUL: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_MUL(subcycle, addr, rd);
        break;
    }
    case OP_DIV: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_DIV(subcycle, addr, rd);
        break;
    }
    case OP_AND: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_AND(subcycle, addr, rd);
        break;
    }
    case OP_IOR: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_IOR(subcycle, addr, rd);
        break;
    }
    case OP_XOR: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_XOR(subcycle, addr, rd);
        break;
    }
    case OP_CMP: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_CMP(subcycle, addr, rd);
        break;
    }
    
    // ===== Register-only instructions =====
    case OP_NOT: {
        uint8_t rd = (IR >> 20) & 0xF;
        do_NOT(subcycle, rd);
        break;
    }
    case OP_PUSH: {
        uint8_t rs = (IR >> 20) & 0xF;
        do_PUSH(subcycle, rs);
        break;
    }
    case OP_POP: {
        uint8_t rd = (IR >> 20) & 0xF;
        do_POP(subcycle, rd);
        break;
    }
    
    // ===== Shifts: register + count =====
    case OP_SHL: {
        uint8_t rd    = (IR >> 20) & 0xF;
        uint8_t count = IR & 0x1F;
        do_SHL(subcycle, rd, count);
        break;
    }
    case OP_SHR: {
        uint8_t rd    = (IR >> 20) & 0xF;
        uint8_t count = IR & 0x1F;
        do_SHR(subcycle, rd, count);
        break;
    }
    case OP_ASR: {
        uint8_t rd    = (IR >> 20) & 0xF;
        uint8_t count = IR & 0x1F;
        do_ASR(subcycle, rd, count);
        break;
    }
    
    // ===== Two-register instructions =====
    case OP_MOV: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_MOV(subcycle, rd, rs);
        break;
    }
    
    // ===== Load-immediate =====
    case OP_LDI: {
        uint8_t  rd  = (IR >> 20) & 0xF;
        uint16_t imm = IR & 0xFFF;
        do_LDI(subcycle, rd, imm);
        break;
    }

    // ===== Register Addition =====
    case OP_ADD_REG: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_ADD_REG(subcycle, rd, rs);
        break;
    }
    case OP_SUB_REG: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_SUB_REG(subcycle, rd, rs);
        break;
    }
    case OP_MUL_REG: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_MUL_REG(subcycle, rd, rs);
        break;
    }
    case OP_DIV_REG: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_DIV_REG(subcycle, rd, rs);
        break;
    }
    case OP_AND_REG: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_AND_REG(subcycle, rd, rs);
        break;
    }
    case OP_IOR_REG: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_IOR_REG(subcycle, rd, rs);
        break;
    }
    case OP_XOR_REG: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_XOR_REG(subcycle, rd, rs);
        break;
    }
    case OP_CMP_REG: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rs = (IR >> 16) & 0xF;
        do_CMP_REG(subcycle, rd, rs);
        break;
    }

    // Register immediate arithmetic
    case OP_ADDI: {
        uint8_t  rd  = (IR >> 20) & 0xF;
        uint16_t raw = IR & 0xFFF;
        uint32_t imm = (raw & 0x800) ? (raw | 0xFFFFF000) : raw;
        do_ADDI(subcycle, rd, imm);
        break;
    }
    case OP_SUBI: {
        uint8_t  rd  = (IR >> 20) & 0xF;
        uint16_t raw = IR & 0xFFF;
        uint32_t imm = (raw & 0x800) ? (raw | 0xFFFFF000) : raw;
        do_SUBI(subcycle, rd, imm);
        break;
    }
    case OP_CMPI: {
        uint8_t  rd  = (IR >> 20) & 0xF;
        uint16_t raw = IR & 0xFFF;
        uint32_t imm = (raw & 0x800) ? (raw | 0xFFFFF000) : raw;
        do_CMPI(subcycle, rd, imm);
        break;
    }

    // ===== Format M-mem: [opcode:8][rd:4][addr:20] =====

    case OP_LDA: {
        uint8_t  rd   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_LDA(subcycle, addr, rd);
        break;
    }
    case OP_STA: {
        uint8_t  rs   = (IR >> 20) & 0xF;
        uint32_t addr = IR & 0x000FFFFF;
        do_STA(subcycle, addr, rs);
        break;
    }

    case OP_LDX: {
        uint8_t rd = (IR >> 20) & 0xF;
        uint8_t rb = (IR >> 16) & 0xF;
        uint8_t ri = (IR >> 12) & 0xF;
        do_LDX(subcycle, rd, rb, ri);
        break;
    }
    case OP_STX: {
        uint8_t rs = (IR >> 20) & 0xF;
        uint8_t rb = (IR >> 16) & 0xF;
        uint8_t ri = (IR >> 12) & 0xF;
        do_STX(subcycle, rs, rb, ri);
        break;
    }

    // ===== Jumps and calls =====
    case OP_JMP: {
        uint32_t addr = IR & 0x000FFFFF;
        do_JMP(subcycle, addr);
        break;
    }
    case OP_JEQ: {
        uint32_t addr = IR & 0x000FFFFF;
        do_JEQ(subcycle, addr);
        break;
    }
    case OP_JNE: {
        uint32_t addr = IR & 0x000FFFFF;
        do_JNE(subcycle, addr);
        break;
    }
    case OP_JLT: {
        uint32_t addr = IR & 0x000FFFFF;
        do_JLT(subcycle, addr);
        break;
    }
    case OP_JGE: {
        uint32_t addr = IR & 0x000FFFFF;
        do_JGE(subcycle, addr);
        break;
    }
    case OP_CALL: {
        uint32_t addr = IR & 0x000FFFFF;
        do_CALL(subcycle, addr);
        break;
    }
    
    default:
        // Unknown opcode, halts.
        if (subcycle == 5) running = false;
        break;
    }
}

void clock_cycle() {
    // The first cycle starts at 0
    uint8_t subcycle = 0;
    // Traverses 8 cycles 0-7 inclusive
    while (subcycle < 8) {
        process_subcycle(subcycle);
        subcycle++;
    }
    return;
}

void dump_registers() {
    printf("PC: %05x  IR: %08x  MAR: %05x  MBR: %08x  FLAGS: %x\n",
       PC, IR, MAR, MBR, FLAGS);
    for (int i = 0; i < NUM_REGS; i++) {
        printf("R%-2d: %08x  ", i, R[i]);
        if (i % 4 == 3) printf("\n");
    }
}

void load_program(uint32_t *program, size_t length) {
    for (size_t i = 0; i < length; i++)
        RAM[i] = program[i];
}

void *net_thread(void *arg) {
    (void)arg;
    while (running) {
        uint32_t val;
        ssize_t n = recv(net_sock, &val, sizeof(val), MSG_WAITALL);
        if (n == (ssize_t)sizeof(val))
            net_rx_val = val;
        else {
            net_connected = false;
            break;
        }
    }
    return NULL;
}

void *cpu_thread(void *arg) {
    (void)arg;
    while (running) clock_cycle();
    return NULL;
}

int main(int argc, char **argv) {
    // Network setup: --listen <port>  or  --connect <host> <port>
    if (argc >= 3 && strcmp(argv[1], "--listen") == 0) {
        int srv = socket(AF_INET, SOCK_STREAM, 0);
        int opt = 1;
        setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
        struct sockaddr_in addr = {0};
        addr.sin_family      = AF_INET;
        addr.sin_addr.s_addr = INADDR_ANY;
        addr.sin_port        = htons((uint16_t)atoi(argv[2]));
        if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0 ||
            listen(srv, 1) != 0) {
            perror("listen");
            return 1;
        }
        printf("Waiting for connection on port %s...\n", argv[2]);
        net_sock = accept(srv, NULL, NULL);
        close(srv);
        if (net_sock < 0) { perror("accept"); return 1; }
        net_role      = 0;
        net_connected = true;
        printf("Opponent connected. You are the left (blue) paddle.\n");

    } else if (argc >= 4 && strcmp(argv[1], "--connect") == 0) {
        net_sock = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in addr = {0};
        addr.sin_family      = AF_INET;
        addr.sin_addr.s_addr = inet_addr(argv[2]);
        addr.sin_port        = htons((uint16_t)atoi(argv[3]));
        printf("Connecting to %s:%s...\n", argv[2], argv[3]);
        if (connect(net_sock, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
            perror("connect");
            return 1;
        }
        net_role      = 1;
        net_connected = true;
        printf("Connected. You are the right (red) paddle.\n");
    }

    load_program(program, PROGRAM_LENGTH);
    PC = 0;
    MAR = 0;
    R[SP] = 0x80000;
    FLAGS = 0;
    running = true;
    frame_pending = false;
    key_state = 0;
    key_press = 0;

    if (SDL_Init(SDL_INIT_VIDEO) != 0) {
        fprintf(stderr, "SDL_Init failed: %s\n", SDL_GetError());
        return 1;
    }
    
    SDL_Window *win = SDL_CreateWindow(
        "emu",
        SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
        SCREEN_W * 3, SCREEN_H * 3,    // window is 3x the native resolution
        0);

    if (!win) {
        fprintf(stderr, "SDL_CreateWindow failed: %s\n", SDL_GetError());
        SDL_Quit();
        return 1;
    }

    SDL_Renderer *ren = SDL_CreateRenderer(
        win, -1,
        SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
    
    if (!ren) {
        fprintf(stderr, "SDL_CreateRenderer failed: %s\n", SDL_GetError());
        SDL_DestroyWindow(win);
        SDL_Quit();
        return 1;
    }

    SDL_Texture *tex = SDL_CreateTexture(
        ren,
        SDL_PIXELFORMAT_ARGB8888,
        SDL_TEXTUREACCESS_STREAMING,
        SCREEN_W, SCREEN_H);    // texture is native resolution; SDL scales on render
    
    if (!tex) {
        fprintf(stderr, "SDL_CreateTexture failed: %s\n", SDL_GetError());
        SDL_DestroyRenderer(ren);
        SDL_DestroyWindow(win);
        SDL_Quit();
        return 1;
    }

    pthread_t cpu;
    if (pthread_create(&cpu, NULL, cpu_thread, NULL) != 0) {
        fprintf(stderr, "pthread_create failed\n");
        SDL_DestroyTexture(tex);
        SDL_DestroyRenderer(ren);
        SDL_DestroyWindow(win);
        SDL_Quit();
        return 1;
    }

    pthread_t net;
    if (net_connected) {
        if (pthread_create(&net, NULL, net_thread, NULL) != 0) {
            fprintf(stderr, "pthread_create (net) failed\n");
        }
    }

    SDL_Event ev;
    while (running) {
        // Pump OS events so the window stays responsive
        while (SDL_PollEvent(&ev)) {
            switch (ev.type) {
                case SDL_QUIT:
                    running = false;
                    break;

                case SDL_MOUSEMOTION:
                    mouse_x = ev.motion.x / 3;     // window is 3x scaled
                    mouse_y = ev.motion.y / 3;
                    break;

                case SDL_MOUSEBUTTONDOWN:
                    if (ev.button.button == SDL_BUTTON_LEFT)  mouse_btn |= 0x1;
                    if (ev.button.button == SDL_BUTTON_RIGHT) mouse_btn |= 0x2;
                    break;

                case SDL_MOUSEBUTTONUP:
                    if (ev.button.button == SDL_BUTTON_LEFT)  mouse_btn &= ~0x1;
                    if (ev.button.button == SDL_BUTTON_RIGHT) mouse_btn &= ~0x2;
                    break;

                case SDL_KEYDOWN:
                    switch (ev.key.keysym.sym) {
                        case SDLK_UP:    
                            key_state |= (1u << 0); 
                            key_press |= (1u << 0); 
                            break;
                        case SDLK_DOWN:  
                            key_state |= (1u << 1); 
                            key_press |= (1u << 1); 
                            break;
                        case SDLK_LEFT:  
                            key_state |= (1u << 2);
                            key_press |= (1u << 2);
                            break;
                        case SDLK_RIGHT: 
                            key_state |= (1u << 3); 
                            key_press |= (1u << 3); 
                            break;
                        case SDLK_SPACE: 
                            key_state |= (1u << 4); 
                            key_press |= (1u << 4); 
                            break;
                        case SDLK_w:     
                            key_state |= (1u << 5); 
                            key_press |= (1u << 5); 
                            break;
                        case SDLK_a:     
                            key_state |= (1u << 6); 
                            key_press |= (1u << 6); 
                            break;
                        case SDLK_s:     
                            key_state |= (1u << 7); 
                            key_press |= (1u << 7); 
                            break;
                        case SDLK_d:     
                            key_state |= (1u << 8); 
                            key_press |= (1u << 8); 
                            break;
                    }
                    break;

                case SDL_KEYUP:
                    switch (ev.key.keysym.sym) {
                        case SDLK_UP:    key_state &= ~(1u << 0); break;
                        case SDLK_DOWN:  key_state &= ~(1u << 1); break;
                        case SDLK_LEFT:  key_state &= ~(1u << 2); break;
                        case SDLK_RIGHT: key_state &= ~(1u << 3); break;
                        case SDLK_SPACE: key_state &= ~(1u << 4); break;
                        case SDLK_w:     key_state &= ~(1u << 5); break;
                        case SDLK_a:     key_state &= ~(1u << 6); break;
                        case SDLK_s:     key_state &= ~(1u << 7); break;
                        case SDLK_d:     key_state &= ~(1u << 8); break;
                    }
                    break;
            }
        }
        // If the CPU has signalled a frame, copy VRAM into the texture
        if (frame_pending) {
            SDL_UpdateTexture(tex, NULL, VRAM, SCREEN_W * sizeof(uint32_t));
            frame_pending = false;
        }

        // Draw the (possibly stale) texture, scaled to fill the window
        SDL_RenderClear(ren);
        SDL_RenderCopy(ren, tex, NULL, NULL);
        SDL_RenderPresent(ren);
    }

    // ----- Shutdown -----
    pthread_join(cpu, NULL);    // wait for CPU thread to actually stop
    if (net_connected) {
        shutdown(net_sock, SHUT_RDWR);
        close(net_sock);
        pthread_join(net, NULL);
    }

    SDL_DestroyTexture(tex);
    SDL_DestroyRenderer(ren);
    SDL_DestroyWindow(win);
    SDL_Quit();

    dump_registers();
    return 0;
}