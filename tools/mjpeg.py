#!/usr/bin/env python3
"""Hostkant van de JPEG-encoder in fpga1768/jpeg_enc.sv: kwantisatietabellen, JPEG-kop, en de Huffman-tabel voor de RTL.

  mjpeg.py tabel > fpga1768/jpeg_tab.sv    maakt de tabelmodule opnieuw
De tabellen zijn de voorbeeldtabellen uit bijlage K van ITU-T T.81."""
import math, struct, sys

ZZ = sorted(range(64), key=lambda i: (i // 8 + i % 8, i % 8 if (i // 8 + i % 8) % 2 == 0 else i // 8))
QY = [16,11,10,16,24,40,51,61,12,12,14,19,26,58,60,55,14,13,16,24,40,57,69,56,14,17,22,29,51,87,80,62,18,22,37,56,68,109,103,77,
      24,35,55,64,81,104,113,92,49,64,78,87,103,121,120,101,72,92,95,98,112,100,103,99]
QC = [17,18,24,47,99,99,99,99,18,21,26,66,99,99,99,99,24,26,56,99,99,99,99,99,47,66,99,99,99,99,99,99] + [99] * 32
DC = [([0,1,5,1,1,1,1,1,1,0,0,0,0,0,0,0], list(range(12))), ([0,3,1,1,1,1,1,1,1,1,1,0,0,0,0,0], list(range(12)))]
AC = [([0,2,1,3,3,2,4,3,5,5,4,4,0,0,1,0x7D], bytes.fromhex(
        "01020300041105122131410613516107227114328191a1082342b1c11552d1f02433627282090a161718191a25262728292a3435363738393a43444546474849"
        "4a535455565758595a636465666768696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5"
        "c6c7c8c9cad2d3d4d5d6d7d8d9dae1e2e3e4e5e6e7e8e9eaf1f2f3f4f5f6f7f8f9fa")),
      ([0,2,1,2,4,4,3,4,7,5,4,4,0,1,2,0x77], bytes.fromhex(
        "0001020311040521310612415107617113223281081442 91a1b1c109233352f0156272d10a162434e125f11718191a262728292a35363738393a43444546474849"
        "4a535455565758595a636465666768696a737475767778797a82838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4"
        "c5c6c7c8c9cad2d3d4d5d6d7d8d9dae2e3e4e5e6e7e8e9eaf2f3f4f5f6f7f8f9fa"))]


def codes(tab):
    n, sym = tab; code = 0; k = 0; uit = {}
    for lengte in range(1, 17):
        for _ in range(n[lengte - 1]): uit[sym[k]] = (lengte, code); code += 1; k += 1
        code <<= 1
    assert k == len(sym); return uit


def kwant(kwaliteit):
    """Twee tabellen in gewone volgorde, geschaald zoals libjpeg dat doet."""
    f = 5000 // kwaliteit if kwaliteit < 50 else 200 - 2 * kwaliteit
    return [[min(255, max(1, (q * f + 50) // 100)) for q in t] for t in (QY, QC)]


def kwant_opdrachten(q, heel=False):
    """De laatste coëfficiënt (plaats 63) wordt standaard altijd nul: tot en met verite_1768_dos17.rbf kon de encoder hem te laat lezen en was de rest van het beeld dan stuk (ronde 51)."""
    return [t << 24 | k << 17 | (round(65536 / q[t][k]) if k < 63 or heel else 0) for t in (0, 1) for k in range(64)]


def jpeg(stroom, b, h, q):
    """Zet kop en slot om de stroom van de encoder: YCbCr 4:2:0, geen herstartmerken."""
    def seg(m, d): return bytes([0xFF, m]) + struct.pack(">H", len(d) + 2) + d
    kop = b"\xff\xd8" + seg(0xE0, b"JFIF\0\1\1\0\0\1\0\1\0\0")
    for t in (0, 1): kop += seg(0xDB, bytes([t]) + bytes(q[t][k] for k in ZZ))
    kop += seg(0xC0, struct.pack(">BHHB", 8, h, b, 3) + bytes([1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1]))
    for t in (0, 1):
        for soort, tab in ((0, DC[t]), (0x10, AC[t])): kop += seg(0xC4, bytes([soort | t]) + bytes(tab[0]) + bytes(tab[1]))
    return kop + seg(0xDA, bytes([3, 1, 0, 2, 0x11, 3, 0x11, 0, 63, 0])) + stroom + b"\xff\xd9"


def tabel():
    r = ["// jpeg_tab.sv - gemaakt door tools/mjpeg.py; niet met de hand wijzigen.", "`default_nettype none",
         "module jpeg_huf (input wire clk, ce, dc, kleur, input wire [7:0] sym, output reg [20:0] q);   // {lengte, code}",
         "    always @(posedge clk) if (ce) case ({dc, kleur, sym})"]
    for d, tabs in ((0, AC), (1, DC)):
        for t in (0, 1):
            for s, (l, c) in sorted(codes(tabs[t]).items()): r.append("        10'h%03x: q <= {5'd%d, 16'h%04x};" % (d << 9 | t << 8 | s, l, c))
    r += ["        default: q <= 21'd0;", "    endcase", "endmodule",
          "module jpeg_zz (input wire [5:0] k, output reg [5:0] n);", "    always @* case (k)"]
    r += ["        6'd%d: n = 6'd%d;" % (k, ZZ[k]) for k in range(63)] + ["        default: n = 6'd63;", "    endcase", "endmodule",
          "module jpeg_cos (input wire [2:0] u, output reg [103:0] c);                // 4096 * C(u)/2 * cos((2x+1)u pi/16), x = 0 in de hoge bits", "    always @* case (u)"]
    for u in range(8):
        w = [round(4096 * .5 * (math.sqrt(.5) if u == 0 else 1) * math.cos((2 * x + 1) * u * math.pi / 16)) for x in range(8)]
        r.append("        3'd%d: c = 104'h%026x;" % (u, int("".join("{:013b}".format(v & 0x1FFF) for v in w), 2)))
    return "\n".join(r + ["    endcase", "endmodule", "`default_nettype wire"]) + "\n"


if __name__ == "__main__":
    if sys.argv[1:] == ["tabel"]: print(tabel(), end="")
    else: sys.exit(__doc__)
