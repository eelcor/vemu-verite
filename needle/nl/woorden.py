"""Woordenlijst voor het Nederlandse beslismodel, in de regels van bitnet/trit.c: 0 = eindteken, dan 256 bytes, dan samenvoegingen, en achteraan KEUZES vrije rijen voor de keuzes."""
import collections, json, re
VOCAB, KEUZES = 4096, 512; SAMEN = VOCAB - KEUZES - 257; EERSTE = VOCAB - KEUZES
SOORT = [0 if c == 32 or 9 <= c <= 13 else 1 if c >= 128 or 97 <= (c | 32) <= 122 else 2 if 48 <= c <= 57 else 3 for c in range(256)]
AF = [b"'s", b"'t", b"'re", b"'ve", b"'m", b"'ll", b"'d"]


def brokken(t):
    t = t.encode(); r = []
    while t:
        n = next((len(a) for a in AF if t.startswith(a)), 0)
        if not n:
            n = i = int(t[0] == 32 and len(t) > 1 and SOORT[t[1]] != 0); s = SOORT[t[i]]
            while n < len(t) and SOORT[t[n]] == s: n += 1
        r.append(t[:n]); t = t[n:]
    return r


def leer(teksten, samen=SAMEN):
    tel = collections.Counter(b for t in teksten for b in brokken(t)); w = [([c + 1 for c in b], n) for b, n in tel.items()]
    paar = collections.Counter(); waar = collections.defaultdict(set)
    for i, (s, n) in enumerate(w):
        for p in zip(s, s[1:]): paar[p] += n; waar[p].add(i)
    uit = []
    for k in range(samen):
        if not paar: break
        p = max(paar, key=lambda x: (paar[x], x)); uit.append(p); nw = 257 + k
        for i in list(waar[p]):
            s, n = w[i]
            for q in zip(s, s[1:]):
                paar[q] -= n
                if paar[q] <= 0: del paar[q]
            r = []; j = 0
            while j < len(s):
                if j + 1 < len(s) and (s[j], s[j + 1]) == p: r.append(nw); j += 2
                else: r.append(s[j]); j += 1
            w[i] = (r, n)
            for q in zip(r, r[1:]): paar[q] += n; waar[q].add(i)
    return uit


class Lijst:
    def __init__(self, samen):
        self.samen = [tuple(p) for p in samen]; self.rang = {p: i for i, p in enumerate(self.samen)}; self.oud = {}
        self.bytes = [b"<|eind|>"] + [bytes([i]) for i in range(256)]
        for a, b in self.samen: self.bytes.append(self.bytes[a] + self.bytes[b])
        self.bytes += [b"<%d>" % i for i in range(VOCAB - len(self.bytes))]

    def _brok(self, b):
        if b in self.oud: return self.oud[b]
        s = [c + 1 for c in b]
        while len(s) > 1:
            r = min((self.rang.get(p, 1 << 30) for p in zip(s, s[1:])))
            if r == 1 << 30: break
            p = self.samen[r]; u = []; j = 0
            while j < len(s):
                if j + 1 < len(s) and (s[j], s[j + 1]) == p: u.append(257 + r); j += 2
                else: u.append(s[j]); j += 1
            s = u
        self.oud[b] = s; return s

    def naar(self, t): return [x for b in brokken(t) for x in self._brok(b)]


def netjes(t): return re.sub(r"\s+", " ", t).strip()
def omschrijf(naam, tekst): return netjes(naam.replace("_", " ") + ": " + tekst)


def lees(pad):                                                          # -> {lijst: (keuzes {naam: omschrijving}, {naam: [berichten]})}
    L = {}; w = []
    for r in open(pad):
        try: o = json.loads(r)
        except ValueError: continue
        if "keuzes" in o: L[o["lijst"]] = (o["keuzes"], {k: [] for k in o["keuzes"]})
        else: w.append(o)
    for o in w:
        if o["lijst"] in L and o["keuze"] in L[o["lijst"]][1]: L[o["lijst"]][1][o["keuze"]] += [netjes(b) for b in o["berichten"]]
    return L
