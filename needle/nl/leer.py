#!/usr/bin/env python3
"""Traint het Nederlandse beslismodel op de voorbeelden van voorbeelden.py.   leer.py voorbeelden.jsonl uit.pt [--stappen 6000] [--met-vast] [--start eerder.pt] [--leraar vectoren.npy]
Het model leest een bericht of een omschrijving van een keuze en geeft een vector; de keuze met het grootste inproduct wint. Zonder --met-vast blijven de lijsten huis en loket helemaal buiten de training."""
import argparse, json, math, os, random, sys, time
import numpy as np, torch, torch.nn.functional as F
from model import Trit, CTX
import woorden
APP = "mps" if torch.backends.mps.is_available() else "cuda" if torch.cuda.is_available() else "cpu"
VAST = ("huis", "loket")


def verdeel(L):                                                         # vaste verdeling: elke tiende algemene lijst is nieuw bij het toetsen; per keuze 1 op de 15 berichten apart
    namen = sorted(n for n in L if n not in VAST); nieuw = {n for n in namen if hash_(n.split(" / ")[0]) % 10 == 0}; return [n for n in namen if n not in nieuw], sorted(nieuw)
def hash_(s): import zlib; return zlib.crc32(s.encode())
def apart(b): return hash_("x" + b) % 15 == 0


def blok(rijen, T=0):
    T = max(T, max(map(len, rijen))); T = min(CTX, -(-T // 8) * 8); x = torch.zeros(len(rijen), T, dtype=torch.long)
    for i, r in enumerate(rijen): x[i, :len(r)] = torch.tensor(r)
    return x.to(APP), torch.tensor([len(r) - 1 for r in rijen], device=APP)


@torch.no_grad()
def vectoren(m, W, teksten, n=256):
    m.eval(); uit = []; volg = sorted(range(len(teksten)), key=lambda i: len(teksten[i]))
    for a in range(0, len(volg), n):
        x, e = blok([[0] + W.naar(teksten[i])[:CTX - 2] + [0] for i in volg[a:a + n]]); uit.append(m(x)[torch.arange(len(e), device=APP), e].float().cpu())
    uit = torch.cat(uit); r = torch.empty_like(uit); r[volg] = uit; m.train(); return r


@torch.no_grad()
def goed(m, W, L, namen, alleen_apart):
    t = n = 0; O = [(l, k, woorden.omschrijf(k, o)) for l in namen for k, o in L[l][0].items()]; B = [(l, k, b) for l in namen for k, bs in L[l][1].items() for b in bs if not alleen_apart or apart(b)]
    if not B: return 0.
    if len(B) > 4000: B = random.Random(1).sample(B, 4000)
    o = m.rij(vectoren(m, W, [x[2] for x in O]).to(APP)).cpu(); v = vectoren(m, W, [x[2] for x in B]); per = {}
    for i, x in enumerate(O): per.setdefault(x[0], []).append(i)
    for x, h in zip(B, v): j = per[x[0]]; t += O[j[int((o[j] @ h).argmax())]][1] == x[1]; n += 1
    return t / n


def proef(m, W, L):                                                     # de 144 vragen uit ../proef.py, met de Nederlandse omschrijvingen; geen enkele zit in de training
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")); from proef import VRAGEN
    v = vectoren(m, W, [x for q in VRAGEN for x in q[2:4]]); r = {}
    for s in VAST:
        ks = list(L[s][0]); o = m.rij(vectoren(m, W, [woorden.omschrijf(k, t) for k, t in L[s][0].items()]).to(APP)).cpu()
        for t in (0, 1): r[s, "en nl".split()[t]] = sum(ks[int((o @ v[2 * i + t]).argmax())] == q[1] for i, q in enumerate(VRAGEN) if q[0] == s)
    return r


def main():
    p = argparse.ArgumentParser(); p.add_argument("data"); p.add_argument("uit"); p.add_argument("--stappen", type=int, default=6000); p.add_argument("--met-vast", action="store_true"); p.add_argument("--start"); p.add_argument("--leraar"); p.add_argument("--lr", type=float, default=1e-3); p.add_argument("--altijd", action="store_true", help="huis en loket in elke stap"); p.add_argument("--ruis", type=float, default=0.); p.add_argument("--zaad", type=int, default=1); p.add_argument("--min", type=float, default=1e9); a = p.parse_args()
    random.seed(a.zaad); torch.manual_seed(a.zaad); L = {n: v for n, v in woorden.lees(a.data).items() if sum(map(len, v[1].values())) > 30}
    oud, nieuw = verdeel(L); leer = oud + ([n for n in VAST if n in L] if a.met_vast else [])
    from proef_tekst import verboden; weg = verboden(); n0 = 0
    for l in L:
        for k in L[l][1]: b = L[l][1][k]; c = [x for x in dict.fromkeys(b) if x.lower().strip(" .?!") not in weg]; n0 += len(b) - len(c); L[l][1][k] = c
    st = torch.load(a.start, map_location="cpu") if a.start else None
    TR = {l: {k: [x for x in b if not apart(x)] for k, b in L[l][1].items()} for l in leer}; T = [x for l in leer for k in TR[l] for x in TR[l][k]] + [woorden.omschrijf(k, o) for l in leer for k, o in L[l][0].items()]
    W = woorden.Lijst(st["samen"] if st else woorden.leer(T)); m = Trit().to(APP)
    if st: m.load_state_dict(st["m"])
    ID = {x: [0] + W.naar(x)[:CTX - 2] + [0] for x in T}; print(f"{len(leer)} lijsten, {sum(len(TR[l]) for l in leer)} keuzes, {len(T)} teksten, {sum(map(len, ID.values()))} woorddelen; {n0} dubbel weg; nieuw: {len(nieuw)} lijsten; {APP}", flush=True)
    LV = None
    if a.leraar: z = np.load(a.leraar, allow_pickle=True); LV = {t: i for i, t in enumerate(z["t"])}; LM = torch.tensor(z["v"], dtype=torch.float32); kop = torch.nn.Linear(384, LM.shape[1]).to(APP)
    if LV and st and st.get("kop"): kop.load_state_dict(st["kop"])
    gr = [x for x in m.parameters() if x.ndim > 1]; kl = [x for x in m.parameters() if x.ndim < 2]; opt = torch.optim.AdamW([dict(params=gr, weight_decay=.02), dict(params=kl, weight_decay=0)] + ([dict(params=kop.parameters(), weight_decay=0)] if LV else []), lr=a.lr, betas=(.9, .98))
    sch = torch.optim.lr_scheduler.LambdaLR(opt, lambda s: min(1, (s + 1) / 300) * (.02 + .98 * .5 * (1 + math.cos(math.pi * min(1, s / a.stappen))))); t0 = time.time(); som = np.zeros(3)
    for s in range(1, a.stappen + 1):
        ls = random.sample(leer, min(16, len(leer))); ls = list(dict.fromkeys([n for n in VAST if n in leer] + ls))[:16] if a.altijd else ls; O = [(l, k) for l in ls for k in TR[l] if TR[l][k]]; gew = random.choices(O, k=160); teksten = [random.choice(TR[l][k]) for l, k in gew] + [woorden.omschrijf(k, L[l][0][k]) for l, k in O]
        x, e = blok([ID[t] for t in teksten]); xr = x
        if a.ruis:                                                      # een deel van de woorddelen in de berichten vervangen door een willekeurig ander; eindtekens en omschrijvingen blijven heel
            mk = torch.rand(x.shape, device=APP) < a.ruis; mk[:, 0] = False; mk[160:] = False; mk &= torch.arange(x.shape[1], device=APP)[None] < e[:, None]; xr = torch.where(mk, torch.randint(1, 257 + len(W.samen), x.shape, device=APP), x)
        h = m(xr); v = h[torch.arange(len(e), device=APP), e]; q, r = v[:160], m.rij(v[160:]); z = q @ r.T
        nr = {o: i for i, o in enumerate(O)}; y = torch.tensor([nr[g] for g in gew], device=APP); zelfde = torch.tensor([[g[0] == o[0] for o in O] for g in gew], device=APP)
        gewoon = torch.logsumexp(q @ m.tabel()[:woorden.EERSTE].T, -1, keepdim=True)
        v1 = F.cross_entropy(torch.cat([z.masked_fill(~zelfde, -1e4), gewoon], 1), y, label_smoothing=0.) + .3 * F.cross_entropy(z, y)
        doel = x[:, 1:].clone(); doel[torch.arange(x.shape[1] - 1, device=APP)[None] >= e[:, None]] = -100; v2 = F.cross_entropy((h[:, :-1] @ m.tabel().T).flatten(0, 1), doel.flatten(), ignore_index=-100)
        v3 = (1 - F.cosine_similarity(kop(v), LM[[LV[t] for t in teksten]].to(APP), dim=-1)).mean() if LV else torch.zeros((), device=APP)
        opt.zero_grad(); (v1 + .3 * v2 + 3 * v3).backward(); torch.nn.utils.clip_grad_norm_(m.parameters(), 1.); opt.step(); sch.step()
        if s % 50 == 0: som += [v1.item(), v2.item(), v3.item()]
        if s % 1000 == 0 or s == a.stappen or s == 200:
            print(f"{s:6} {time.time() - t0:5.0f} s  keuze {som[0] / (s % 1000 or 1000) * 50:.3f} taal {som[1] / (s % 1000 or 1000) * 50:.3f} leraar {som[2] / (s % 1000 or 1000) * 50:.3f} | goed: bekende lijsten {goed(m, W, L, leer, True):.1%}, nieuwe lijsten {goed(m, W, L, nieuw, False):.1%}", flush=True); som[:] = 0 if s % 1000 == 0 else som
            torch.save(dict(m=m.state_dict(), samen=W.samen, kop=kop.state_dict() if LV else None, leer=leer, nieuw=nieuw), a.uit)
    if VAST[0] in L: print("proef:", proef(m, W, L), flush=True)


if __name__ == "__main__": main()
