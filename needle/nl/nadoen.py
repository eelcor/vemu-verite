#!/usr/bin/env python3
"""Leert het model gewoon Nederlands: bij elke zin de vector van bge-m3 nadoen, zonder keuzes.   nadoen.py gewoon voorbeelden.jsonl uit.pt [--stappen 8000]
gewoon.txt en gewoon.npy komen van gewoon.py. Daarna verder met leer.py --start uit.pt. Er wordt gemeten op apart gehouden berichten van bekende lijsten; daarop wordt gekozen, niet op de onbekende lijsten."""
import argparse, math, os, random, time
import numpy as np, torch, torch.nn.functional as F
import leer, woorden
from leer import APP, blok
from model import Trit


def verlies(v, k, d, tau=.05):                                          # v: eigen vector, k: vertaald naar de maat van de leraar, d: de leraar
    k = F.normalize(k, dim=-1); n = F.normalize(v, dim=-1); wie = torch.arange(len(v), device=v.device); zelf = torch.eye(len(v), device=v.device, dtype=torch.bool)
    doel = (d @ d.T / tau).masked_fill(zelf, -1e4); mijn = (n @ n.T / tau).masked_fill(zelf, -1e4)
    return (1 - (k * d).sum(-1)).mean(), F.cross_entropy(k @ d.T / tau, wie), F.kl_div(F.log_softmax(mijn, -1), F.softmax(doel, -1), reduction="batchmean")   # richting, herkennen, en dezelfde onderlinge afstanden


def main():
    p = argparse.ArgumentParser(); p.add_argument("gewoon"); p.add_argument("data"); p.add_argument("uit"); p.add_argument("--stappen", type=int, default=8000); p.add_argument("--b", type=int, default=384); p.add_argument("--lr", type=float, default=1.5e-3); p.add_argument("--meet", type=int, default=1000); p.add_argument("--verder", action="store_true"); a = p.parse_args()
    random.seed(1); torch.manual_seed(1); T = open(a.gewoon + ".txt").read().split("\n")[:-1]; V = np.load(a.gewoon + ".npy", mmap_mode="r"); assert len(T) == len(V) and all(V[i].any() for i in range(0, len(T), 97)) and V[-1].any()
    L = {n: v for n, v in woorden.lees(a.data).items() if sum(map(len, v[1].values())) > 30}; oud, nieuw = leer.verdeel(L); bekend = oud + [n for n in leer.VAST if n in L]
    st = torch.load(a.uit, map_location="cpu") if a.verder else None; W = woorden.Lijst(st["samen"] if st else woorden.leer(T)); ID = [[0] + W.naar(t)[:60] + [0] for t in T]; m = Trit(.05).to(APP); kop = torch.nn.Linear(384, 1024).to(APP); s0 = 0
    P = list(m.parameters()); opt = torch.optim.AdamW([dict(params=[x for x in P if x.ndim > 1], weight_decay=.02), dict(params=[x for x in P if x.ndim < 2] + list(kop.parameters()), weight_decay=0)], lr=a.lr, betas=(.9, .98))
    if st: m.load_state_dict(st["m"]); kop.load_state_dict(st["kop"]); opt.load_state_dict(st["opt"]); s0 = st["stap"]
    print(f"{len(T)} zinnen, {sum(map(len, ID)) / len(ID):.1f} woorddelen gemiddeld; {len(bekend)} bekende en {len(nieuw)} onbekende lijsten; {APP}", flush=True)
    volg = []; som = np.zeros(4); t0 = time.time(); beurt = torch.optim.lr_scheduler.LambdaLR(opt, lambda s: min(1, (s + 1) / 500) * (.02 + .98 * .5 * (1 + math.cos(math.pi * min(1, s / a.stappen)))), last_epoch=s0 - 1 if s0 else -1)
    for s in range(s0 + 1, a.stappen + 1):
        if not volg:                                                    # elke ronde alle zinnen, met zinnen van ongeveer gelijke lengte bij elkaar
            r = list(range(len(T))); random.shuffle(r); volg = [sorted(r[i:i + 8 * a.b], key=lambda j: len(ID[j])) for i in range(0, len(r), 8 * a.b)]; volg = [g[i:i + a.b] for g in volg for i in range(0, len(g) - a.b + 1, a.b)]; random.shuffle(volg)
        j = volg.pop(); x, e = blok([ID[i] for i in j]); d = F.normalize(torch.tensor(V[np.sort(j)].astype(np.float32)), dim=-1); d = d[np.argsort(np.argsort(j))].to(APP)
        h = m(x); v = h[torch.arange(len(e), device=APP), e]; v1, v2, v3 = verlies(v, kop(v), d); doel = x[:, 1:].clone(); doel[torch.arange(x.shape[1] - 1, device=APP)[None] >= e[:, None]] = -100
        k = slice(0, 96); v4 = F.cross_entropy((h[k, :-1] @ m.tabel()[:woorden.EERSTE].T).flatten(0, 1), doel[k].flatten(), ignore_index=-100)   # een beetje gewoon taalmodel erbij
        opt.zero_grad(); (3 * v1 + .5 * v2 + v3 + .1 * v4).backward(); torch.nn.utils.clip_grad_norm_(P, 1.); opt.step(); beurt.step()
        if s % 25 == 0: som += [v1.item(), v2.item(), v3.item(), v4.item()]
        if s % a.meet == 0 or s == a.stappen:
            r = [leer.goed(m, W, L, n, w) for n, w in ((bekend, True), (nieuw, False)) if n]; q = som / max(1, a.meet // 25); som[:] = 0
            print(f"{s:6} {time.time() - t0:5.0f} s  richting {q[0]:.3f} herkennen {q[1]:.3f} afstanden {q[2]:.3f} taal {q[3]:.2f} | zonder te leren kiezen: bekende lijsten apart {r[0]:.1%}, onbekende lijsten {r[-1]:.1%}", flush=True)
            torch.save(dict(m=m.state_dict(), samen=W.samen, kop=kop.state_dict(), opt=opt.state_dict(), stap=s, leer=bekend, nieuw=nieuw), a.uit + ".tijdelijk"); os.replace(a.uit + ".tijdelijk", a.uit)


if __name__ == "__main__": main()
