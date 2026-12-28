#!/usr/bin/env python3
"""vasm - kleine assembler voor de RISC-kern van de Rendition Vérité V2x00.

Syntaxis zoals de disassembler van vemu. Uitvoer: <naam>.ram.bin (vanaf adres 0) en,
als er code boven 0xFFFE0000 staat, <naam>.rom.bin (128 KB BIOS-ROM). Big-endian.

  label:            .org 0x100          .word 0x12345678
  add %130, %128, %129      add %130, %128, #5      addv / addvs (vectorparen)
  li %128, #0x1234          lui %128, #0x1122
  lw %128, 2(%131)          sw 2(%131), %128        (offset in elementen, zoals de hardware)
  bnez %130, label          rjmp label   jmp label   jmprl ra, (%140)   halt #0
  step x %128, %130, %132   stepv xy %128, %130, %132   tri %128, %130, %132
  sprii spr4, #0x1000       spri spr4, %130         spr (%131), %130
Registers: %0..%255, namen (zero, fifo, swfifo, seg, flag, clip, timer, drawctl, npfifo,
winclip, riscintr, sp, ra, fp, ira), a0..a31 (= %128..%159), q0..q15 (= %160..%175), s0[k]..s3[k].
"""
import re
import sys

ALU = ["add", "sub", "andn", "subf", "and", "or", "nor", "xor", "mul", "mulsr8", "mulsr16",
       "mulsr24", "mulsr32", "mulsr31", "clip", "f2i"]
G4 = {"addif": 0x40, "subif": 0x41, "subfif": 0x43, "addsl8": 0x4B}               # alleen imm
G45 = {"seedsr": 2, "rotr": 4, "sl": 5, "asr": 6, "sr": 7, "slt": 8, "sltu": 9, "seq": 10, "min": 12, "max": 13}
BR = {"bez": 0x60, "bnez": 0x61, "bgez": 0x62, "blz": 0x63, "bgz": 0x64, "blez": 0x65}
LD = {"lb": 0x70, "lh": 0x71, "lw": 0x72, "pre": 0x73, "lv": 0x74, "lvra": 0x75}
ST = {"sb": 0x78, "sh": 0x79, "sw": 0x7A, "sv": 0x7C, "sy": 0x7D, "scr": 0x7E, "scb": 0x7F}
UNP = {"getxy": 0xC0, "getyx": 0xC1, "getra": 0xC2, "getgb": 0xC3}
STEP = {"x": 0xD0, "y": 0xD0, "q": 0xD1, "r": 0xD2, "v": 0xD2, "i": 0xD3, "u": 0xD3, "f": 0xD4,
        "g": 0xD5, "b": 0xD5, "z": 0xD6, "a": 0xD6, "cnt": 0xD7}
STEPV = {"xy": 0xD8, "qu": 0xD9, "rv": 0xDA, "iv": 0xDB, "zv": 0xDC, "gb": 0xDD, "za": 0xDE, "cnt": 0xDF}
DRAW = {"drawp": 0xE0, "rdrawp": 0xE1, "drawpxy": 0xE4, "rdrawpxy": 0xE5, "draw1": 0xF0, "rdraw1": 0xF1,
        "draw2": 0xF2, "rdraw2": 0xF3, "draw3": 0xF8, "rdraw3": 0xF9, "draw4": 0xFA, "rdraw4": 0xFB,
        "draw5": 0xFC, "rdraw5": 0xFD, "tri": 0xFE,
        "mbltfo": 0xE7, "fill": 0xE8, "mbrush": 0xE9, "mblt": 0xEA, "mbltf": 0xEB, "cbrush8": 0xEC,
        "cbrush16": 0xED, "cbrush32": 0xEE, "cbltf": 0xEF}
CONSTS = ("zero zer1 if0_5 msb b0msk b1msk b2msk b3msk h0msk h1msk b0b2msk b1b3msk zer2 minus1 zer3 if1_0 "
          "allfs bit16 fpfrac bit25 bit23 bit17 b000 b800 c000 c800 d000 d800 e000 e800 f000 f800").split()
NAMES = {**{n: k for k, n in enumerate(CONSTS)}, "msk12": 56, "msk11": 57, "swfifo": 32, "fifo": 33, "seed": 34, "seg": 35, "scale": 36,
         "flag": 37, "clip": 38, "timer": 39, "drawctl": 40, "npswfifo": 40, "npfifo": 41, "winclip": 46,
         "riscintr": 47, "sp": 252, "ira": 253, "ra": 254, "fp": 255}


def reg(t):
    t = t.strip()
    if t.startswith("%"):
        return int(t[1:], 0)
    if t in NAMES:
        return NAMES[t]
    m = re.fullmatch(r"a(\d+)", t)
    if m and int(m.group(1)) < 32:
        return 128 + int(m.group(1))
    m = re.fullmatch(r"q(\d+)", t)
    if m and int(m.group(1)) < 16:
        return 160 + int(m.group(1))
    m = re.fullmatch(r"s([0-3])\[(\d+)\]", t)
    if m:
        return 0x40 | int(m.group(1)) << 4 | int(m.group(2))
    raise ValueError("onbekend register: " + t)


def num(t, labels):
    t = t.strip().lstrip("#")
    if t in labels:
        return labels[t]
    return int(t, 0)


def memop(t):
    m = re.fullmatch(r"\s*(-?\w+)\s*\(\s*([^)]+)\)\s*", t)
    if not m:
        raise ValueError("verwacht offset(reg): " + t)
    off = int(m.group(1), 0)
    if not 0 <= off <= 255:
        raise ValueError("offset moet 0..255 zijn (zonder teken): " + t)
    return off, reg(m.group(2))


def encode(mn, ops, pc, L):
    w = lambda op, d=0, s2=0, s1=0: (op << 24) | ((d & 255) << 16) | ((s2 & 255) << 8) | (s1 & 255)
    isimm = lambda t: t.strip().startswith("#")
    base = mn
    if mn in ALU or (mn.endswith("vs") and mn[:-2] in ALU) or (mn.endswith("v") and mn[:-1] in ALU and mn != "sv" and mn != "lv"):
        if mn in ALU:
            k = ALU.index(mn)
            if mn == "clip":
                return w(0x0E if isimm(ops[1]) else 0x1E, 0, reg(ops[0]), num(ops[1], L) if isimm(ops[1]) else reg(ops[1]))
            if isimm(ops[2]):
                return w(0x00 | k, reg(ops[0]), reg(ops[1]), num(ops[2], L))
            return w(0x10 | k, reg(ops[0]), reg(ops[1]), reg(ops[2]))
        vs = mn.endswith("vs")
        k = ALU.index(mn[:-2] if vs else mn[:-1])
        if k == 14:
            return w(0x3E if vs else 0x2E, 0, reg(ops[0]), reg(ops[1]))
        return w((0x30 if vs else 0x20) | k, reg(ops[0]), reg(ops[1]), reg(ops[2]))
    if mn in G4:
        return w(G4[mn], reg(ops[0]), reg(ops[1]), num(ops[2], L))
    if mn in G45:
        k = G45[mn]
        return w(0x40 | k, reg(ops[0]), reg(ops[1]), num(ops[2], L)) if isimm(ops[2]) else w(0x50 | k, reg(ops[0]), reg(ops[1]), reg(ops[2]))
    if mn == "abs":
        return w(0x52, reg(ops[0]), 0, reg(ops[1]))
    if mn == "at":
        return w(0x5E, reg(ops[0]), reg(ops[1]), reg(ops[2]))
    if mn == "sprii":
        return (0x4E << 24) | ((num(ops[1], L) & 0xFFFF) << 8) | int(ops[0].strip()[3:])
    if mn == "spri":
        return w(0x4F, 0, reg(ops[1]), int(ops[0].strip()[3:]))
    if mn == "spr":
        return w(0x5F, 0, reg(ops[1]), reg(ops[0].strip().strip("()")))
    if mn in BR:
        off = (num(ops[1], L) - (pc + 4)) >> 2
        return (BR[mn] << 24) | ((off & 0xFFFF) << 8) | reg(ops[0])
    if mn in ("rjmp", "rjmpl"):
        off = (num(ops[0], L) - (pc + 4)) >> 2
        return ((0x68 if mn == "rjmp" else 0x6A) << 24) | (off & 0xFFFFFF)
    if mn in ("jmp", "jmpl"):
        return ((0x6C if mn == "jmp" else 0x6E) << 24) | ((num(ops[0], L) >> 2) & 0xFFFFFF)
    if mn == "getpc":
        return w(0x6B, reg(ops[0]))
    if mn == "halt":
        return (0x6D << 24) | (num(ops[0], L) & 0xFFFFFF if ops and ops[0] else 0)
    if mn == "jmprl":
        return w(0x6F, reg(ops[0]), 0, reg(ops[1].strip().strip("()")))
    if mn in LD:
        if mn == "pre":
            off, b = memop(ops[0]); return w(0x73, 0, off, b)
        off, b = memop(ops[1]); return w(LD[mn], reg(ops[0]), off, b)
    if mn in ("li", "lui"):
        return ((0x76 if mn == "li" else 0x77) << 24) | ((reg(ops[0]) & 255) << 16) | (num(ops[1], L) & 0xFFFF)
    if mn in ST:
        off, b = memop(ops[0]); return w(ST[mn], off, reg(ops[1]), b)
    if mn in UNP:
        return w(UNP[mn], reg(ops[0]), 0, reg(ops[1]))
    if mn == "sort":
        return w(0xC4, reg(ops[0]), reg(ops[1]), reg(ops[2]))
    if mn in DRAW:
        return w(DRAW[mn], reg(ops[0]), reg(ops[1]), reg(ops[2]))
    if mn == "nop":
        return w(0x00, 0, 0, 0)               # add zero, zero, #0
    raise ValueError("onbekende instructie: " + base)


def assemble(src):
    lines = []
    for ln in src.splitlines():
        ln = ln.split(";")[0].strip()
        if not ln:
            continue
        while ":" in ln and re.match(r"^[A-Za-z_]\w*:", ln):
            lab, ln = ln.split(":", 1)
            lines.append(("label", lab.strip(), None))
            ln = ln.strip()
        if ln:
            lines.append(("insn", ln, None))
    labels = {}
    for pass_ in (0, 1):
        pc, labels_out, words = 0, {}, {}
        for kind, t, _ in lines:
            if kind == "label":
                labels_out[t] = pc
                continue
            parts = t.split(None, 1)
            mn, rest = parts[0].lower(), (parts[1] if len(parts) > 1 else "")
            if mn == ".org":
                pc = int(rest, 0) & 0xFFFFFFFF; continue
            if mn == ".word":
                words[pc] = num(rest, labels) & 0xFFFFFFFF if pass_ else 0; pc += 4; continue
            if mn in ("step", "stepv"):
                sub, rest = rest.split(None, 1)
                op = (STEP if mn == "step" else STEPV)[sub.lower()]
                ops = [o.strip() for o in rest.split(",")]
                words[pc] = (op << 24) | (reg(ops[0]) << 16) | (reg(ops[1]) << 8) | reg(ops[2]); pc += 4; continue
            ops = [o for o in re.split(r",(?![^(]*\))", rest)] if rest else []
            words[pc] = encode(mn, ops, pc, labels) if pass_ else 0
            pc = (pc + 4) & 0xFFFFFFFF
        labels = labels_out
    return words, labels


def main():
    src, out = sys.argv[1], sys.argv[2]
    words, labels = assemble(open(src).read())
    ram = {a: w for a, w in words.items() if a < 0x01000000}
    rom = {a: w for a, w in words.items() if a >= 0xFFFE0000}
    if ram:
        img = bytearray(max(ram) + 4)
        for a, w in ram.items():
            img[a:a + 4] = w.to_bytes(4, "big")
        open(out + ".ram.bin", "wb").write(img)
    if rom:
        img = bytearray(b"\xff" * 0x20000)
        for a, w in rom.items():
            o = a - 0xFFFE0000
            img[o:o + 4] = w.to_bytes(4, "big")
        open(out + ".rom.bin", "wb").write(img)
    sys.stderr.write("%d woorden, labels: %s\n" % (len(words), ", ".join("%s=%#x" % kv for kv in labels.items())))


if __name__ == "__main__":
    main()
