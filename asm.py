#!/usr/bin/env python3
"""
Assembler for the 32-bit machine.
Usage: python3 asm.py input.asm output.h
Also writes output.hex (one word per line) for $readmemh.
"""

import os
import sys

OPCODES = {
    'NOP':   0x00,
    'HLT':   0x01,
    'ADD':   0x02,
    'SUB':   0x03,
    'MUL':   0x04,
    'DIV':   0x05,
    'AND':   0x06,
    'IOR':   0x07,
    'XOR':   0x08,
    'NOT':   0x09,
    'SHL':   0x0A,
    'SHR':   0x0B,
    'ASR':   0x0C,
    'CMP':   0x0D,
    'MOV':   0x0E,
    'LDI':   0x0F,
    'PUSH':  0x10,
    'POP':   0x11,
    'ADDI':  0x28,
    'SUBI':  0x29,
    'CMPI':  0x2A,
    'LDX':   0x30,
    'STX':   0x31,
    'LDA':   0x80,
    'STA':   0x81,
    'JMP':   0xC0,
    'JEQ':   0xC1,
    'JNE':   0xC2,
    'JLT':   0xC3,
    'JGE':   0xC4,
    'CALL':  0xC5,
    'RET':   0xC6,
}

# Register-register variants. Same mnemonics as above; the assembler
# picks which encoding to emit based on operand types.
REG_OPCODES = {
    'ADD':  0x20,
    'SUB':  0x21,
    'MUL':  0x22,
    'DIV':  0x23,
    'AND':  0x24,
    'IOR':  0x25,
    'XOR':  0x26,
    'CMP':  0x27,
}

PREDEFINED_SYMBOLS = {
    'MMIO_TTY_OUT':   0xFFF00,
    'MMIO_TTY_IN':    0xFFF01,
    'MMIO_HALT':      0xFFF02,
    'MMIO_VSYNC':     0xFFF03,
    'MMIO_MOUSE_X':   0xFFF04,
    'MMIO_MOUSE_Y':   0xFFF05,
    'MMIO_MOUSE_BTN': 0xFFF06,
    'MMIO_KEYS':      0xFFF07,
    'MMIO_KEY_PRESS': 0xFFF08,
    'MMIO_NET_TX':    0xFFF09,
    'MMIO_NET_RX':    0xFFF0A,
    'MMIO_NET_STATUS':0xFFF0B,
    'MMIO_NET_ROLE':  0xFFF0C,
    'VRAM_BASE':      0xE0000,
    'VRAM_END':       0xEC000,
    'SP':             15,
}

def readSource(path):
    with open(path, "r") as file:
        fileStr = file.read()
    return asm2dict(fileStr)

def asm2dict(s):
    L = []
    for lineno, line in enumerate(s.splitlines(), start=1):
        result = tokenize_line(line)
        if result is not None:
            result['lineno'] = lineno
            L.append(result)
    return L


def tokenize_line(line):
    idx = line.find(';')
    if idx >= 0:
        line = line[:idx]
    line = line.strip()
    if not line:
        return None

    d = {'label': None, 'mnemonic': None, 'operands': []}

    parts = line.split(None, 1)
    if parts[0].endswith(':'):
        d['label'] = parts[0][:-1]
        rest = parts[1] if len(parts) > 1 else ''
    else:
        rest = line

    if rest:
        parts = rest.split(None, 1)
        d['mnemonic'] = parts[0].upper()
        rest = parts[1] if len(parts) > 1 else ''

    if rest.strip():
        d['operands'] = [piece.strip() for piece in rest.split(',')]

    return d

def build_labels(lines):
    labels = dict(PREDEFINED_SYMBOLS)
    address = 0
    for line in lines:
        if line['label']:
            name = line['label']
            if name in labels:
                raise ValueError(
                    f"line {line['lineno']}: label '{name}' already defined"
                )
            labels[name] = address
        if line['mnemonic']:
            address += instruction_size(line, labels)
    return labels


def instruction_size(line, labels):
    """How many words this line will emit. Almost always 1, but .fill emits N."""
    if line['mnemonic'] == '.FILL':
        if len(line['operands']) != 2:
            raise ValueError(
                f"line {line['lineno']}: .fill expects 2 operands (count, value)"
            )
        # The count must be a literal number, not a forward reference,
        # because we need it to compute addresses in pass 1.
        try:
            count = parse_number(line['operands'][0], labels, line['lineno'])
        except ValueError:
            raise ValueError(
                f"line {line['lineno']}: .fill count must be a literal "
                f"or already-defined symbol"
            )
        if count < 0:
            raise ValueError(f"line {line['lineno']}: .fill count cannot be negative")
        return count
    return 1

def is_register(s):
    """Return True if s looks like a register name (R0-R15 or SP)."""
    s = s.strip().upper()
    if s == 'SP':
        return True
    if s.startswith('R') and s[1:].isdigit():
        n = int(s[1:])
        return 0 <= n <= 15
    return False

def parse_register(s, lineno):
    """Parse 'R0'..'R15' or 'SP'. Return integer 0-15."""
    s = s.upper()
    if s == 'SP':
        return 15
    if s.startswith('R'):
        try:
            n = int(s[1:])
            if 0 <= n <= 15:
                return n
        except ValueError:
            pass
    raise ValueError(f"line {lineno}: invalid register '{s}'")


def parse_number(s, labels, lineno):
    """Parse a numeric literal or label reference. Return integer."""
    s = s.strip()
    try:
        if s.startswith('0x') or s.startswith('-0x'):
            return int(s, 16)
        if s.startswith('0b') or s.startswith('-0b'):
            return int(s, 2)
        return int(s, 10)
    except ValueError:
        pass
    if s in labels:
        return labels[s]
    raise ValueError(f"line {lineno}: undefined symbol '{s}'")


def check_range(value, bits, signed, lineno, what):
    """Verify value fits in `bits` bits. Returns the value masked to those bits."""
    if signed:
        lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    else:
        lo, hi = 0, (1 << bits) - 1
    if not (lo <= value <= hi):
        raise ValueError(
            f"line {lineno}: {what} {value} out of range [{lo}, {hi}]"
        )
    return value & ((1 << bits) - 1)


def expect_operands(line, n):
    if len(line['operands']) != n:
        raise ValueError(
            f"line {line['lineno']}: {line['mnemonic']} expects {n} "
            f"operand(s), got {len(line['operands'])}"
        )


def encode_instruction(line, labels):
    mnemonic = line['mnemonic']
    operands = line['operands']
    lineno = line['lineno']

    # .WORD: just the value
    if mnemonic == '.WORD':
        expect_operands(line, 1)
        value = parse_number(operands[0], labels, lineno)
        return value & 0xFFFFFFFF

    # .FILL: returns a list of `count` copies of `value`
    if mnemonic == '.FILL':
        expect_operands(line, 2)
        count = parse_number(operands[0], labels, lineno)
        value = parse_number(operands[1], labels, lineno) & 0xFFFFFFFF
        if count < 0:
            raise ValueError(f"line {lineno}: .fill count cannot be negative")
        return [value] * count

    if mnemonic not in OPCODES:
        raise ValueError(f"line {lineno}: unknown mnemonic '{mnemonic}'")

    op = OPCODES[mnemonic]

    if mnemonic in ('NOP', 'HLT', 'RET'):
        expect_operands(line, 0)
        return op << 24

    if mnemonic in ('NOT', 'PUSH', 'POP'):
        expect_operands(line, 1)
        rd = parse_register(operands[0], lineno)
        return (op << 24) | (rd << 20)

    if mnemonic == 'MOV':
        expect_operands(line, 2)
        rd = parse_register(operands[0], lineno)
        rs = parse_register(operands[1], lineno)
        return (op << 24) | (rd << 20) | (rs << 16)

    if mnemonic == 'LDI':
        expect_operands(line, 2)
        rd = parse_register(operands[0], lineno)
        imm = parse_number(operands[1], labels, lineno)
        imm = check_range(imm, 12, signed=True, lineno=lineno, what='immediate')
        return (op << 24) | (rd << 20) | (imm & 0xFFF)

    if mnemonic in ('SHL', 'SHR', 'ASR'):
        expect_operands(line, 2)
        rd = parse_register(operands[0], lineno)
        count = parse_number(operands[1], labels, lineno)
        count = check_range(count, 5, signed=False, lineno=lineno, what='shift count')
        return (op << 24) | (rd << 20) | count

    if mnemonic in ('ADD', 'SUB', 'MUL', 'DIV', 'AND', 'IOR', 'XOR', 'CMP'):
        expect_operands(line, 2)
        rd = parse_register(operands[0], lineno)
        if is_register(operands[1]):
            # Register-register form
            rs = parse_register(operands[1], lineno)
            reg_op = REG_OPCODES[mnemonic]
            return (reg_op << 24) | (rd << 20) | (rs << 16)
        else:
            # Register-memory form
            addr = parse_number(operands[1], labels, lineno)
            addr = check_range(addr, 20, signed=False, lineno=lineno, what='address')
            return (op << 24) | (rd << 20) | addr
        
    if mnemonic in ('ADDI', 'SUBI', 'CMPI'):
        expect_operands(line, 2)
        rd = parse_register(operands[0], lineno)
        imm = parse_number(operands[1], labels, lineno)
        imm = check_range(imm, 12, signed=True, lineno=lineno, what='immediate')
        return (op << 24) | (rd << 20) | (imm & 0xFFF)

    if mnemonic in ('LDA', 'STA'):
        expect_operands(line, 2)
        rd = parse_register(operands[0], lineno)
        addr = parse_number(operands[1], labels, lineno)
        addr = check_range(addr, 20, signed=False, lineno=lineno, what='address')
        return (op << 24) | (rd << 20) | addr
    
    if mnemonic in ('LDX', 'STX'):
        expect_operands(line, 3)
        rd = parse_register(operands[0], lineno)
        rb = parse_register(operands[1], lineno)
        ri = parse_register(operands[2], lineno)
        return (op << 24) | (rd << 20) | (rb << 16) | (ri << 12)

    if mnemonic in ('JMP', 'JEQ', 'JNE', 'JLT', 'JGE', 'CALL'):
        expect_operands(line, 1)
        addr = parse_number(operands[0], labels, lineno)
        addr = check_range(addr, 20, signed=False, lineno=lineno, what='address')
        return (op << 24) | addr

    raise ValueError(f"line {lineno}: encoding for '{mnemonic}' not implemented")


def encode_program(lines, labels):
    result = []
    for line in lines:
        if line['mnemonic']:
            word = encode_instruction(line, labels)
            if isinstance(word, list):
                # .FILL produces multiple words; only label the first one
                for i, w in enumerate(word):
                    if i == 0:
                        result.append((w, line))
                    else:
                        # subsequent words share the line for the comment but
                        # don't repeat it; we'll detect this in the writer
                        result.append((w, None))
            else:
                result.append((word, line))
    return result

def format_line_comment(line):
    parts = []
    if line['label']:
        parts.append(f"{line['label']}:")
    parts.append(line['mnemonic'])
    if line['operands']:
        parts.append(', '.join(line['operands']))
    return ' '.join(parts)

def write_header(path, encoded):
    with open(path, 'w') as f:
        f.write("// Auto-generated by asm.py - do not edit\n")
        f.write("#ifndef PROGRAM_H\n")
        f.write("#define PROGRAM_H\n")
        f.write("#include <stdint.h>\n\n")
        f.write("uint32_t program[] = {\n")
        for addr, (word, line) in enumerate(encoded):
            if line is not None:
                comment = format_line_comment(line)
                f.write(f"    0x{word:08X},    // [0x{addr:03X}] {comment}\n")
            else:
                # continuation of a .fill — no per-row comment
                f.write(f"    0x{word:08X},    // [0x{addr:03X}]\n")
        f.write("};\n\n")
        f.write("#define PROGRAM_LENGTH (sizeof(program) / sizeof(uint32_t))\n\n")
        f.write("#endif\n")

def write_hex(path, encoded):
    """One 8-digit hex word per line, for $readmemh in the SV testbench."""
    with open(path, 'w') as f:
        for word, _ in encoded:
            f.write(f"{word:08X}\n")

def main():
    if len(sys.argv) != 3:
        print("Usage: python3 asm.py input.asm output.h", file=sys.stderr)
        sys.exit(1)

    src_path, out_path = sys.argv[1], sys.argv[2]
    hex_path = os.path.splitext(out_path)[0] + '.hex'

    try:
        lines = readSource(src_path)
        labels = build_labels(lines)
        encoded = encode_program(lines, labels)
        write_header(out_path, encoded)
        write_hex(hex_path, encoded)
    except (ValueError, OSError) as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)

    print(f"assembled {len(encoded)} words into {out_path} and {hex_path}")
    user_labels = sorted(k for k in labels if k not in PREDEFINED_SYMBOLS)
    if user_labels:
        print(f"labels: {', '.join(user_labels)}")


if __name__ == "__main__":
    main()