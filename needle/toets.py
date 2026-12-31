#!/usr/bin/env python3
"""Toetst needle.c met zelfgemaakte kleine modellen (willekeurige gewichten); geen download nodig.   toets.py | toets.py --kapot | toets.py --echt (met model/needle3.cact)"""
import math, os, re, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
import numpy as np
import ref
from kies import Kern, MODEL

HIER = os.path.dirname(os.path.abspath(__file__)); np.seterr(all="ignore"); fout = 0
def goed(naam, ok, extra=""):
    global fout; fout += not ok; print(f"  {'goed' if ok else 'FOUT'}  {naam} {extra}", flush=True)


def maak(pad, zaad, lagen=3, d=256, koppen=4, kvk=2, qk=48, vocab=320, vakken=37, plekken=(1,), globaal=2, venster=6):
    g = np.random.default_rng(zaad); v = d // koppen; T = []; cb2 = [-.1332, -.0399, .04, .1335]; cb4 = list(np.sort(np.concatenate([-(x := np.linspace(.0069, .16, 8) ** 1.1), x])))
    def f16(a): a = np.asarray(a, np.float16); T.append((1, a.shape, a.tobytes(), 0, 0))
    def cq(rij, kol, bits=2, maat=1.):
        idx = g.integers(0, 1 << bits, (rij, kol), dtype=np.uint8); p = 8 // bits
        T.append((3, (rij, kol), sum(idx[:, i::p] << i * bits for i in range(p)).astype(np.uint8).tobytes() + (maat * g.uniform(.3, 1, (rij, kol // 128))).astype(np.float16).tobytes(), 128, bits))
    r = lambda *n, s=1.: g.normal(0, s, n)
    cq(vocab, d, 4)
    for _ in range(lagen):
        f16(r(d, s=.3)); cq(koppen * qk, d); cq(kvk * qk, d); cq(kvk * v, d)
        for n in (koppen * qk, kvk * qk, kvk * v): f16(r(3, n, s=.5))
        f16(r(qk, s=.2)); f16(r(qk, s=.2)); cq(d, d); cq(d, d); f16(r(d, s=.3)); f16([g.normal()]); f16(r(d, s=.3))
        for i in range(5): f16(r(1024, s=.5) + (i != 2))
        for _ in range(6): f16(r(32, 32, s=.18))
        f16(r(d, 8, s=.1)); f16(r(8, 1024, s=.5))
    for _ in range(3): f16(abs(r(lagen, s=.3)) + .01)
    f16(r(lagen, 4)); f16(r(lagen, 4)); f16(r(lagen, 4, 4, s=8.))
    for b in (4, 4, 16): cq(lagen * b, 4 * d, 4)
    for _ in range(2): T.append((2, (1024,), g.permutation(1024).astype(np.float32).tobytes(), 0, 0))
    for _ in plekken: cq(6 * vakken if d == 768 else 2 * vakken, 128, maat=30.); cq(d, 128 * (6 if d == 768 else 2)); cq(d, 128 * (6 if d == 768 else 2)); f16(r(4, d, s=.5))
    f16(r(d, s=.3))
    st = [("<pad>", 2), ("</s>", 2), ("<s>", 2), ("<unk>", 1), ("<a>", 3)] + [(f"<0x{i:02X}>", 4) for i in range(256)] + [(c, 0) for c in ("ab", "bc", "abc", "a", "b", "c", "\u2581")]
    raw = struct.pack("<IIIIIBBH", len(st), 0, 1, 2, 3, 0, 1, 0) + b"".join(struct.pack("<fBH", -i, so, len(a.encode())) + a.encode() for i, (a, so) in enumerate(st)); T.append((4, (), raw, 0, 0))
    tab = 6 if d == 768 else 2; kop = [ref.TAG, len(T), 28, 0, 8, vocab, vocab, d, koppen, kvk, lagen, qk, v, 8192, 1024, 4, venster, sum(1 << i for i in [globaal]), 0, 3, vakken, 128, tab, 4, 3, 0, 2, 2, 3, 0, 0, len(plekken), *plekken, *[0] * (16 - len(plekken))]
    b = bytearray(struct.pack("<48If", *kop, 100000.) + np.array(cb2 + [0] * 8 + cb4, np.float32).tobytes()); o = len(b) + 44 * len(T); lijf = bytearray()
    for so, vorm, blob, gr, bi in T:
        while (o + len(lijf)) % 64: lijf += b"\0"
        b += struct.pack("<BBHIIIIQQII", so, len(vorm), 0, *(list(vorm) + [0] * 4)[:4], o + len(lijf), len(blob), gr, bi); lijf += blob
    open(pad, "wb").write(b + lijf)


def bouw(uit, bron=None):
    subprocess.run(["cc", "-std=c99", "-O2", "-Wall", "-Wextra", "-Werror", "-I", HIER, "-o", uit, f"{HIER}/needle.c", bron or f"{HIER}/kern.c", f"{HIER}/../bitnet/kern.c", "-lm"], check=True)


def lijkt(prog, pad, ids, *opt, diepte=0):                              # kleinste cosinus over de plaatsen
    m = ref.Needle(pad, diepte); z = m(ids, True)
    r = subprocess.run([prog, pad, *opt, *(["--diepte", str(diepte)] if diepte else [])], input="".join(f"t {i}\na\n" for i in ids), capture_output=True, text=True).stdout.split("\n")
    y = [np.array(a.split(), float) for a in r[1::2] if a]
    if len(y) != len(ids): return -1.
    return min(float(a @ b / np.linalg.norm(a) / np.linalg.norm(b)) if a.any() else 0 for a, b in zip(y, z))


FOUTEN = [("verkeerde schuif van de taps", "hist + (size_t)(pos - j) * n", "hist + (size_t)pos * n"), ("venster een te ruim", "pos - m->venster + 1", "pos - m->venster"), ("venster vergeten", "l->globaal || pos < m->venster", "1"),
          ("n-gram zonder vorige woorden", "s->ids[pos - j] : 0", "s->ids[pos] : 0"), ("n-gram op de eerste plaats", "pos >= orde - 1 ? e->tab.n[r] : 0", "e->tab.n[r]"), ("hash zonder vermenging", "a ^= a >> 15;", ""),
          ("draaiing vergeten", "x[i] = a * c[i] - b * sn[i]; x[i + h] = b * c[i] + a * sn[i];", "x[i] = a * 16384; x[i + h] = b * 16384;"), ("mengen met te weinig ronden", "s->b.sink * 2", "2"),
          ("banen verwisseld", "K[a][b] = s_pas(1, M[a][b], 24)", "K[a][b] = s_pas(1, M[b][a], 24)"), ("poort vergeten", "sigm(m, s_pas(s->y[h * V + j], gp, FS + 4), FS + 4)", "32768"), ("silu wordt sigmoide", "q[i] = a * sigm(m, a, FS + 4)", "q[i] = (I)16384 * sigm(m, a, FS + 4)"),
          ("tweede verwisseling vergeten", "q[m->p2[i]]", "q[i]"), ("voorwaarde vergeten", "k = (1 << 14) + s_pas(k, cs, 14)", "k = 1 << 14"), ("b2 vergeten", " + l->b2[i]", ""), ("Kronecker gespiegeld", "b->g[k * N + j]", "b->g[j * N + k]"),
          ("uitdemping van n-gram", "pos - 3 * j) * d", "pos - 2 * j) * d"), ("sigmoide van negatief", "v < 0 ? 65536 - s : s", "s"), ("verschil met u vergeten", "dy = y[j] - u[j]", "dy = y[j]"), ("kv-koppen verkeerd verdeeld", "g = h / (H / K)", "g = h % K"), ("softmax zonder schaal van v", "schuif(e * u.m, n)", "schuif(e * u.m, 24)")]


def klein(prog, map_):
    g = np.random.default_rng(5); r = []
    for i, k in enumerate((dict(zaad=1), dict(zaad=2, plekken=(0, 2), globaal=1), dict(zaad=3, lagen=5, plekken=(4,), venster=3))):
        pad = f"{map_}/{i}.cact"; r.append(lijkt(prog, pad, [int(x) for x in g.integers(4, 320, 14)], diepte=3 if i == 2 else 0))
    return r


def main():
    with tempfile.TemporaryDirectory() as t:
        for i, k in enumerate((dict(zaad=1), dict(zaad=2, plekken=(0, 2), globaal=1), dict(zaad=3, lagen=5, plekken=(4,), venster=3))): maak(f"{t}/{i}.cact", **k)
        prog = f"{t}/needle"; bouw(prog)
        if "--kapot" in sys.argv:
            bron = open(f"{HIER}/kern.c").read(); basis = klein(prog, t); print("  ongewijzigd:", *(f"{x:.5f}" for x in basis))
            def een(a):
                i, (naam, oud, nieuw) = a
                if bron.count(oud) < 1: return naam, None
                open(f"{t}/k{i}.c", "w").write(bron.replace(oud, nieuw)); subprocess.run(["cc", "-std=c99", "-O2", "-w", "-I", HIER, "-o", f"{t}/k{i}", f"{HIER}/needle.c", f"{t}/k{i}.c", f"{HIER}/../bitnet/kern.c", "-lm"], check=True)
                return naam, min(klein(f"{t}/k{i}", t))
            with ThreadPoolExecutor(4) as p:
                for naam, x in p.map(een, enumerate(FOUTEN)): goed(f"fout gevonden: {naam}", x is not None and not x > GRENS, "" if x is None else f"({x:.4f})")
        else:
            for i, x in enumerate(klein(prog, t)): goed(f"klein model {i + 1}: C gelijk aan de maatstaf", x > GRENS, f"(cosinus minstens {x:.5f})")
            goed("geen kommagetal in kern.c", not re.search(r"\b(float|double)\b|math\.h", re.sub(r"//.*", "", open(f"{HIER}/kern.c").read())))
            goed("volgorde van de lagen bij minder diepte", ref.ladder(20, 8) == [0, 4, 6, 9, 11, 14, 16, 19] and ref.ladder(20, 12) == [0, 2, 4, 6, 7, 9, 11, 12, 14, 16, 17, 19])
            k = Kern(prog=prog, model=f"{t}/0.cact"); ids = [5, 9, 70, 200, 31, 8]; k.naar(ids); a = k._("a"); k.naar([5, 9, 70, 11, 12]); k.naar(ids); goed("teruggaan geeft dezelfde uitkomst", k._("a") == a and k.nieuw == 3)
            w = k.w; goed("tokenizer", w.naar("abc<a>b \u00e9") == [w.nr[b"abc"][0], 4, w.nr[b"b"][0], w.nr["\u2581".encode()][0], w.byte[0xC3], w.byte[0xA9]] and w.terug(w.naar("abc b \u00e9")) == "abc b \u00e9")
            s = k.kies("ab", {"abc": "a", "bca": "b"}, ijk=True); goed("kiezen geeft kansen die samen 1 zijn", abs(sum(s.values()) - 1) < 1e-9 and all(0 < x < 1 for x in s.values()))
            b = open(f"{t}/0.cact", "rb").read()
            for naam, c in (("afgekapt", b[:len(b) // 2]), ("ander merk", b"\x83" + b[1:]), ("andere volgorde", b[:308 + 44] + b[308 + 88:308 + 132] + b[308 + 88:])):
                open(f"{t}/x.cact", "wb").write(c); goed(f"weigert een bestand: {naam}", subprocess.run([prog, f"{t}/x.cact"], stdin=subprocess.DEVNULL, capture_output=True).returncode == 2)
        if "--echt" in sys.argv:
            q = Kern(prog=prog).w.naar(ref.vraag("wake me up at 7", [{"name": "set_alarm", "description": "Set an alarm."}])); x = lijkt(prog, MODEL, [2] + q); goed("het echte model: C gelijk aan de maatstaf", x > .999, f"(cosinus minstens {x:.5f})")
    print(f"{fout} fout"); return fout > 0


GRENS = .9998
if __name__ == "__main__": sys.exit(main())
