"""Needle 3 met kommagetallen, als maatstaf voor needle.c. Eigen code; de rekenregels en het bestandsformaat komen uit de openbare beschrijving van Cactus (Apache 2.0).

Rekent de hele rij in een keer (dus zonder KV-cache), anders dan de C-versie: zo vinden fouten in de ene de andere niet vanzelf terug.
"""
import math, struct
import numpy as np

TAG = 0x05E12A84
VELDEN = ("tag n_tensors n_cb kv_venster kv_bits vocab uit_vocab d koppen kv_koppen lagen qk v ctx hada banen venster glob_lo glob_hi taps "
          "vakken sub tabellen e_taps e_dil e_zaad n_orden o0 o1 o2 o3 n_plekken").split()


def hadamard(n):
    h = np.ones((1, 1), np.float32)
    while len(h) < n: h = np.block([[h, h], [h, -h]])
    return h / math.sqrt(n)


class Bestand:
    def __init__(self, pad):
        raw = open(pad, "rb").read()
        kop = struct.unpack_from("<48If", raw)
        self.__dict__.update(zip(VELDEN, kop))
        if self.tag != TAG: raise ValueError("geen Needle 3-bestand")
        self.orden = [self.o0, self.o1, self.o2, self.o3][:self.n_orden]
        self.plekken = list(kop[32:32 + self.n_plekken]); self.theta = kop[48]
        self.globaal = [i for i in range(self.lagen) if (self.glob_lo | self.glob_hi << 32) >> i & 1]
        cb = np.frombuffer(raw, np.float32, self.n_cb, 196)
        cbs = {2: cb[:4], 3: cb[4:12], 4: cb[12:28]}
        self.t = []
        for i in range(self.n_tensors):
            r = struct.unpack_from("<BBHIIIIQQII", raw, 196 + 4 * self.n_cb + 44 * i)
            vorm, plek, n, groep, bits = r[3:3 + r[1]], r[7], r[8], r[9], r[10]
            b = raw[plek:plek + n]
            if r[0] == 1: a = np.frombuffer(b, np.float16).reshape(vorm).astype(np.float32)
            elif r[0] == 2: a = np.frombuffer(b, np.float32).reshape(vorm)
            elif r[0] == 3:
                rij, kol = vorm; kp = -(-kol // groep) * groep
                bb = np.frombuffer(b, np.uint8, rij * kp * bits // 8).reshape(rij, -1)
                if bits == 2: idx = (bb[..., None] >> np.array([0, 2, 4, 6])) & 3
                elif bits == 4: idx = (bb[..., None] >> np.array([0, 4])) & 15
                else: raise ValueError(f"{bits} bits")
                nm = np.frombuffer(b, np.float16, rij * kp // groep, rij * kp * bits // 8).astype(np.float32)
                w = cbs[bits][idx.reshape(rij, -1, groep)] * nm.reshape(rij, -1, 1)
                a = (w @ hadamard(groep)).reshape(rij, kp)[:, :kol]
            else: a = b
            self.t.append(a)


def sig(x): return 1 / (1 + np.exp(-x))
def softmax(x):
    x = np.exp(x - x.max(-1, keepdims=True)); return x / x.sum(-1, keepdims=True)
def lse(x, as_):
    m = x.max(as_, keepdims=True); return m + np.log(np.exp(x - m).sum(as_, keepdims=True))
def rms(x): return x / np.sqrt((x.astype(np.float32) ** 2).mean(-1, keepdims=True) + 1e-6)
def q8(x):                                                              # afronden op int8, met de grootste van de vector als schaal
    m = np.abs(x).max(-1, keepdims=True) / 127; m = np.where(m > 0, m, 1)
    return np.clip(np.round(x / m), -128, 127) * m
def schuif(x, k): return x if k == 0 else np.concatenate([np.zeros_like(x[:k]), x[:-k]])[:len(x)] if k < len(x) else np.zeros_like(x)


def ladder(n, diepte):
    keus = [0, n - 1]
    while len(keus) < diepte:
        s = sorted(keus); _, l, r = max(((b - a, a, b) for a, b in zip(s, s[1:]) if b - a > 1), key=lambda t: (t[0], -t[1]))
        keus.append((l + r) // 2)
    return sorted(keus)


class Needle:
    def __init__(self, pad, diepte=0):
        f = self.f = Bestand(pad); t = iter(f.t)
        self.emb = next(t)
        namen = ("n_in q k v qt kt vt qn kn gate uit post ag pre d1 d2 b2 d3 d4 w1a w1b w2a w2b w3a w3b cv cu").split()
        self.l = [{n: next(t) for n in namen} for _ in range(f.lagen)]
        for n in "a_pre a_post a_res b_pre b_post b_res phi_pre phi_post phi_res".split():
            a = next(t).reshape(f.lagen, *((-1, f.banen * f.d) if n[0] == "p" else ()) or (-1,))
            for i in range(f.lagen): self.l[i][n] = a[i]
        self.p1, self.p2 = next(t).astype(int), next(t).astype(int)
        self.eng = {p: [next(t) for _ in range(4)] for p in f.plekken}
        self.eind = next(t)
        self.rest = list(t)
        self.actief = ladder(f.lagen, diepte or f.lagen)

    def engram(self, ids, plek):
        f = self.f; tab, kp, vp, taps = self.eng[plek]
        u = ids.astype(np.uint64); koppen = f.tabellen // f.n_orden; delen = []
        for oi, orde in enumerate(f.orden):
            for h in range(koppen):
                acc = np.full(len(u), (0x9E3779B9 * (oi * (f.e_zaad or koppen) + h + 1)) & 0xFFFFFFFF, np.uint64)
                for j in range(orde): acc = ((acc ^ schuif(u, j)) * np.uint64(0x01000193)) & np.uint64(0xFFFFFFFF)
                acc ^= acc >> np.uint64(15)
                e = tab[(acc % np.uint64(f.vakken)).astype(int) + (oi * koppen + h) * f.vakken].copy()
                e[:orde - 1] = 0; delen.append(e)
        e = q8(np.concatenate(delen, -1)); v = e @ vp.T
        return e @ kp.T, sum(taps[j] * schuif(v, j * f.e_dil) for j in range(f.e_taps))

    def blok(self, l, x, i):
        f = self.f; T = len(x)
        if i in self.eng:
            k, v = self.engram(self.ids, i)
            x = x + sig((rms(x) * rms(k)).sum(-1, keepdims=True) / math.sqrt(f.d)) * v
        h = q8(rms(x) * (1 + l["n_in"]))
        q, k, v = (sum(l[n + "t"][j] * schuif(h @ l[n].T, j) for j in range(f.taps)) for n in "qkv")
        q = rms(q.reshape(T, f.koppen, f.qk)) * (1 + l["qn"]); k = rms(k.reshape(T, f.kv_koppen, f.qk)) * (1 + l["kn"]); v = v.reshape(T, f.kv_koppen, f.v)
        hoek = np.arange(T)[:, None] * (1 / f.theta ** (np.arange(0, f.qk, 2) / f.qk))[None]
        c, s = np.cos(hoek)[:, None].astype(np.float32), np.sin(hoek)[:, None].astype(np.float32); m = f.qk // 2
        dr = lambda z: np.concatenate([z[..., :m] * c - z[..., m:] * s, z[..., m:] * c + z[..., :m] * s], -1)
        q, k, v = q8(dr(q)), q8(dr(k)), q8(v)
        per = f.koppen // f.kv_koppen; pos = np.arange(T); af = pos[:, None] - pos[None]
        mag = (af >= 0) & ((af < f.venster) | (i in f.globaal))
        o = np.concatenate([softmax(np.where(mag, q[:, a] @ k[:, a // per].T / math.sqrt(f.qk), -1e30)) @ v[:, a // per] for a in range(f.koppen)], -1)
        o = q8(o * sig(h @ l["gate"].T)) @ l["uit"].T
        x = x + sig(l["ag"]) * rms(o) * (1 + l["post"])
        z = rms(x) * (1 + l["pre"]); n = f.hada; b = l["w1a"].shape[0]
        con = 1 + softmax(z @ l["cv"]) @ l["cu"]
        kr = lambda y, a, bb: (a.T @ y.reshape(T, b, -1) @ bb).reshape(T, n)
        y = kr(l["d1"] * np.pad(z, ((0, 0), (0, n - f.d))), l["w1a"], l["w1b"])[:, self.p1]
        y = l["d2"] * con * y + l["b2"]
        y = kr(y * sig(y), l["w2a"], l["w2b"])[:, self.p2]
        return x + (l["d4"] * kr(l["d3"] * y, l["w3a"], l["w3b"]))[:, :f.d]

    def __call__(self, ids, alles=False):
        f = self.f; self.ids = np.asarray(ids); n = f.banen; T = len(ids)
        x = np.repeat((self.emb[self.ids] * math.sqrt(f.d))[:, None], n, 1); self.tussen = []
        for pl, i in enumerate(self.actief):
            l = self.l[i]; baan = np.eye(n, dtype=np.float32)[pl % n]
            nx = q8(rms(x.reshape(T, -1)))
            u = (sig(l["a_pre"] * (nx @ l["phi_pre"].T) + l["b_pre"] + 8 * baan - 4)[..., None] * x).sum(1)
            y = self.blok(l, u, i) - u
            post = 2 * sig(l["a_post"] * (nx @ l["phi_post"].T) + l["b_post"] - 4 * (1 - baan))
            r = (l["a_res"] * (nx @ l["phi_res"].T) + l["b_res"]).reshape(T, n, n)
            for _ in range(20): r = r - lse(r, -1); r = r - lse(r, -2)
            x = np.exp(r) @ x + post[..., None] * y[:, None]
            self.tussen.append(x.mean(1))
        self.h = rms(x.mean(1)) * (1 + self.eind)
        z = self.h if alles else self.h[-1:]
        return q8(z) @ self.emb.T


class Woorden:                                                          # de tokenizer uit het bestand: SentencePiece BPE
    def __init__(self, raw):
        n, self.pad, self.eos, self.bos, self.unk, self.voor, _, _ = struct.unpack_from("<IIIIIBBH", raw); o = 24; self.st = []
        for _ in range(n):
            s, soort, lang = struct.unpack_from("<fBH", raw, o); self.st.append((raw[o + 7:o + 7 + lang], s, soort)); o += 7 + lang
        self.nr = {a: (i, s) for i, (a, s, so) in enumerate(self.st) if so == 0}
        self.vast = {a: i for i, (a, _, so) in enumerate(self.st) if so == 3}
        self.byte = {int(a[3:5], 16): i for i, (a, _, so) in enumerate(self.st) if so == 4}

    def _bpe(self, tekst):
        s = [c.encode() for c in tekst.replace(" ", "\u2581")]
        while True:
            best = max(((self.nr[a + b][1], -i) for i, (a, b) in enumerate(zip(s, s[1:])) if a + b in self.nr), default=None)
            if best is None: break
            i = -best[1]; s[i:i + 2] = [s[i] + s[i + 1]]
        uit = []
        for a in s: uit += [self.nr[a][0]] if a in self.nr else [self.byte[c] for c in a]
        return uit

    def naar(self, tekst):
        import re
        uit = []
        for d in re.split("(" + "|".join(re.escape(a.decode()) for a in sorted(self.vast, key=len, reverse=True)) + ")", tekst):
            if d.encode() in self.vast: uit.append(self.vast[d.encode()])
            elif d: uit += self._bpe(d)
        return uit

    def terug(self, ids):
        r = b""
        for i in ids:
            a, _, so = self.st[i]; r += bytes([int(a[3:5], 16)]) if so == 4 else a
        return r.decode("utf-8", "replace").replace("\u2581", " ")


def vraag(tekst, tools, systeem=""):
    import json
    return ("<|im_start|>system\n" + systeem + "<|im_end|>\n" if systeem else "") + "<|im_start|>user\n<tools>" + json.dumps(tools, separators=(",", ":"), ensure_ascii=False) \
        + "</tools>\n" + tekst + "<|im_end|>\n<|im_start|>assistant\n"
