"""Maakt een Quartus-proefproject van zSST (Voodoo 1, Apache-2.0, github.com/nand2mario/zSST) voor de Arria 10: kopie van de bron met
Intel-geheugenaanwijzingen, plus een omhulsel dat alle aansluitingen via schuifregisters naar enkele pennen brengt.
Alleen bedoeld om klok en ruimte te meten.  Gebruik: proef_zsst.py <map zSST> <uitvoermap> [periode in ns] [tabel]
Met tabel: negen vermenigvuldigingen achter elkaar (de grootte van de kleinere textuurlagen) worden een vaste tabel; getoetst met fpga1768/tb_zsst_tabel.sv."""
import os, re, shutil, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "pc")); import zsst_herstel
PAKKET = """// Eigen bouwsteen voor zSST op de Arria 10: ruimte (8 bits per texel) van alle lagen onder een lod, en maal een macht van twee zonder vermenigvuldiger
package zsst_tabel;
    typedef logic [0:511][17:0] tabel_t;
    function automatic tabel_t maak();
        tabel_t r; int s, w, h, lw, lh;
        for (int i = 0; i < 512; i++) begin                 // i = {tlod[22:18], lod}
            w = 256; h = 256; s = 0;
            if (i[6]) h = h >> i[8:7]; else w = w >> i[8:7];
            for (int l = 0; l < 9; l++) if (l < i[3:0] && (!i[5] || l[0] == i[4])) begin
                lw = w >> l; lh = h >> l; s += (lw == 0 ? 1 : lw) * (lh == 0 ? 1 : lh); end
            r[i] = 18'(s); end
        return r;
    endfunction
    localparam tabel_t LAGEN = maak();
    function automatic logic [23:0] lagen(input logic [31:0] tlod, input logic [3:0] lod, input logic breed);
        return breed ? {5'd0, LAGEN[{tlod[22:18], lod}], 1'b0} : {6'd0, LAGEN[{tlod[22:18], lod}]};
    endfunction
    function automatic logic [23:0] maal(input logic [8:0] y, w);
        logic [23:0] r; r = '0; for (int i = 0; i < 9; i++) if (w[i]) r |= 24'(y) << i; return r;
    endfunction
endpackage
"""
def met_tabel(r, t):
    if r.endswith(("texture_address.sv", "texture_layout.sv")):
        lod = "resident_lod" if "address" in r else "lod"
        t, n = re.subn(r"prefix_bytes = 24'd0;\n\s*for \(level.*?\n        end\n", f"prefix_bytes = zsst_tabel::lagen(tlod, {lod}, is_16bit);\n", t, flags=re.S); assert n == 1
        for o, w in (("y * row_width * (word_texel ? 2 : 1)", "(zsst_tabel::maal(y, row_width) << word_texel)"), ("tex_t * level_width * (is_16bit ? 2 : 1)", "zsst_tabel::maal({1'b0, tex_t}, level_width) << is_16bit")):
            t = t.replace(o, w)
        assert t.count("zsst_tabel::maal") == 1
    return t
VERTAAL = {"distributed": "MLAB, no_rw_check", "block": "M20K"}
def bronnen(bron, uit, tabel):
    """Zet de bron van zSST met aanwijzingen voor Intel in uit; geeft de namen in de volgorde van Quartus. Ook gebruikt door pc/quartus.py."""
    mk = open(f"{bron}/Makefile").read(); mk = mk[mk.index("RTL := \\") + 8:mk.index(".PHONY")]; namen, teller = [], {}
    if tabel: open(f"{uit}/zsst_tabel.sv", "w").write(PAKKET); namen.append("zsst_tabel.sv")
    for r in re.findall(r"\S+\.sv", mk):
        t = zsst_herstel.herstel(r, open(f"{bron}/{r}").read())       # fout in zSST, zie pc/zsst_herstel.py
        def v(m): teller[m[1]] = teller.get(m[1], 0) + 1; return 'ramstyle = "%s"' % VERTAAL[m[1]]
        t = re.sub(r'\bram_style\s*=\s*"(\w+)"', v, t)
        t = re.sub(r'keep = "true", max_fanout = (\d+)', r'maxfan = \1', t)
        if tabel: t = met_tabel(r, t)
        n = r.replace("/", "_"); open(f"{uit}/{n}", "w").write(t); namen.append(n)
    shutil.copy(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "pc/voodoo_lod.sv"), uit); namen.append("voodoo_lod.sv")     # het textuurniveau, zie pc/zsst_herstel.py
    if zsst_herstel.TWEE: shutil.copy(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "pc/voodoo2_tmus.sv"), uit); namen.append("voodoo2_tmus.sv")
    print("geheugenaanwijzingen vertaald:", teller); return namen
def proef():
    bron, uit = sys.argv[1:3]; periode = float(sys.argv[3]) if len(sys.argv) > 3 else 10.0; tabel = "tabel" in sys.argv[4:]
    shutil.rmtree(uit, ignore_errors=True); os.makedirs(uit); namen = bronnen(bron, uit, tabel)
    t = open(f"{bron}/sst1_device.sv").read(); t = re.sub(r"//.*", "", t[t.index(") (") + 3:t.index(");\n    import")])
    inn, uitg = [], []
    for p in t.split(","):
        m = re.match(r"\s*(input|output)\s+(?:logic|wire)?\s*(sst1_pkg::\w+)?\s*(\[(\d+):(\d+)\])?\s*(\w+)\s*$", p); assert m, p
        if m[6] in ("clk", "reset_n"): continue
        (inn if m[1] == "input" else uitg).append((m[6], f"$bits({m[2]})" if m[2] else str(int(m[4]) - int(m[5]) + 1 if m[3] else 1)))
    def verbind(l, w):
        k, s = [], "0"
        for n, b in l: k.append(f".{n}({w}[{s} +: {b}])"); s += "+" + b
        return k, s
    ki, ni = verbind(inn, "in_q"); ku, nu = verbind(uitg, "uit_w")
    open(f"{uit}/proef.sv", "w").write(f"""module proef(input wire clk_u59, input wire d, input wire rst_n, output reg q);
    localparam NI = {ni}, NU = {nu};
    reg [NI-1:0] sch, in_q; reg [NU-1:0] uit_q, uit_s; reg [10:0] n; reg r1, r2;
    wire [NU-1:0] uit_w;
    always @(posedge clk_u59) begin
        r1 <= rst_n; r2 <= r1; n <= n + 1'b1;
        sch <= {{sch[NI-2:0], d}}; in_q <= sch;
        uit_q <= uit_w; uit_s <= &n ? uit_q : {{1'b0, uit_s[NU-1:1]}}; q <= uit_s[0];
    end
    sst1_device voodoo (.clk(clk_u59), .reset_n(r2),
        {', '.join(ki + ku)});
endmodule
""")
    q = ['set_global_assignment -name FAMILY "Arria 10"', "set_global_assignment -name DEVICE 10AXF40AA", "set_global_assignment -name TOP_LEVEL_ENTITY proef",
         "set_global_assignment -name PROJECT_OUTPUT_DIRECTORY uit", "set_global_assignment -name NUM_PARALLEL_PROCESSORS 12",
         "set_global_assignment -name VERILOG_CONSTANT_LOOP_LIMIT 100000", "set_global_assignment -name VERILOG_NON_CONSTANT_LOOP_LIMIT 100000",
         'set_global_assignment -name OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"', "set_global_assignment -name SDC_FILE proef.sdc",
         'set_global_assignment -name VERILOG_MACRO "SYNTHESIS=1"',
         "set_location_assignment PIN_AP20 -to clk_u59", 'set_instance_assignment -name IO_STANDARD "1.8 V" -to clk_u59']
    q += ["set_global_assignment -name SYSTEMVERILOG_FILE " + n for n in namen + ["proef.sv"]]
    open(f"{uit}/proef.qsf", "w").write("\n".join(q) + "\n"); open(f"{uit}/proef.qpf", "w").write('PROJECT_REVISION = "proef"\n')
    open(f"{uit}/proef.sdc", "w").write(f"create_clock -name clk -period {periode} [get_ports clk_u59]\nderive_clock_uncertainty\nset_false_path -from [get_ports {{d rst_n}}]\nset_false_path -to [get_ports q]\n")
if __name__ == "__main__": proef()
