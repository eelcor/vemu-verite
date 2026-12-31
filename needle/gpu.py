#!/usr/bin/env python3
"""Needle 3 op een videokaart, met torch en KV-geheugen: hoe lang duurt een beslissing?   gpu.py model.cact vragen.json [diepte ...]
vragen.json komt van gpu_vragen.py: per vraag de woorddelen van de vaste kop (met de keuzes), de rest, en de vervolgen per keuze."""
import json, sys, time
import numpy as np, torch, math
import torch.nn.functional as F
from ref import Needle, ladder
D = "cuda" if torch.cuda.is_available() else "cpu"; T_ = torch.float16 if D == "cuda" else torch.float32


def rms(x): x = x.float(); return x / (x.square().mean(-1, keepdim=True) + 1e-6).sqrt()
def q8(x): x = x.float(); m = x.abs().amax(-1, keepdim=True) / 127; m = torch.where(m > 0, m, 1.); return (x / m).round().clamp(-128, 127) * m


class Kaart:
    def __init__(self, pad, diepte):
        n = Needle(pad, diepte); self.f = f = n.f; self.actief = n.actief
        g = lambda a: torch.tensor(np.asarray(a), device=D, dtype=torch.float32)
        self.emb = g(n.emb); self.l = {i: {k: g(v) for k, v in n.l[i].items()} for i in n.actief}; self.p1, self.p2 = (torch.tensor(p, device=D) for p in (n.p1, n.p2))
        for l in self.l.values():
            for k in ("q", "k", "v", "uit", "gate"): l[k] = l[k].to(T_)
        self.eng = {p: (g(e[0]).to(T_), g(e[1]).to(T_), g(e[2]).to(T_), g(e[3])) for p, e in n.eng.items() if p in n.actief}
        self.eind = g(n.eind); h = torch.arange(f.ctx, device=D)[:, None] / f.theta ** (torch.arange(0, f.qk, 2, device=D) / f.qk); self.c, self.s = h.cos()[None, :, None], h.sin()[None, :, None]
        self.hw = {}

    def mm(self, x, w): return (x.to(T_) @ w.T.to(T_)).float()

    def engram(self, ids, plek, n0):                                    # ids: hele rij tot nu toe; alleen de plaatsen vanaf n0 komen terug
        f = self.f; tab, kp, vp, taps = self.eng[plek]; koppen = f.tabellen // f.n_orden; uit = []; a0 = max(0, n0 - (f.e_taps - 1) * f.e_dil); T = ids.shape[1]; pos = torch.arange(a0, T, device=D)
        for oi, orde in enumerate(f.orden):
            for h in range(koppen):
                acc = torch.full((len(ids), T - a0), (0x9E3779B9 * (oi * (f.e_zaad or koppen) + h + 1)) & 0xFFFFFFFF, device=D)
                for j in range(orde): acc = ((acc ^ torch.where(pos >= j, ids[:, (pos - j).clamp(min=0)], 0)) * 0x01000193) & 0xFFFFFFFF
                acc = acc ^ acc >> 15; uit.append(tab[acc % f.vakken + (oi * koppen + h) * f.vakken] * (pos >= orde - 1)[None, :, None])
        e = q8(torch.cat(uit, -1)); v = self.mm(e, vp); r = 0
        for j in range(f.e_taps): r = r + taps[j] * F.pad(v, (0, 0, j * f.e_dil, 0))[:, :T - a0]
        return self.mm(e[:, n0 - a0:], kp), r[:, n0 - a0:]

    def stap(self, ids, oud=None, alles=False):                         # oud = stand van het KV-geheugen; ids bevat de hele rij
        f = self.f; n0 = oud["n"] if oud else 0; B, T = ids.shape; N = T - n0; b = f.banen; nieuw = {"n": T}
        x = (self.emb[ids[:, n0:]] * math.sqrt(f.d))[:, :, None].expand(-1, -1, b, -1)
        pos = torch.arange(n0, T, device=D); af = pos[:, None] - torch.arange(T, device=D)[None]; mg = af >= 0; ml = mg & (af < f.venster); dr = lambda z: torch.cat([z[..., :f.qk // 2] * self.c[:, n0:T] - z[..., f.qk // 2:] * self.s[:, n0:T], z[..., f.qk // 2:] * self.c[:, n0:T] + z[..., :f.qk // 2] * self.s[:, n0:T]], -1)
        for pl, i in enumerate(self.actief):
            l = self.l[i]; baan = torch.eye(b, device=D)[pl % b]; nx = q8(rms(x.reshape(B, N, -1)))
            u = (torch.sigmoid(l["a_pre"] * self.mm(nx, l["phi_pre"]) + l["b_pre"] + 8 * baan - 4)[..., None] * x).sum(2); y = u
            if i in self.eng: k, v = self.engram(ids, i, n0); y = y + torch.sigmoid((rms(y) * rms(k)).sum(-1, keepdim=True) / math.sqrt(f.d)) * v
            h = q8(rms(y) * (1 + l["n_in"])); r = []
            st = oud[i] if oud else None; nw = {}
            for n in "qkv":
                p = self.mm(h, l[n]); q = torch.cat([st[n + "p"] if st else p.new_zeros(B, f.taps - 1, p.shape[-1]), p], 1); nw[n + "p"] = q[:, -(f.taps - 1):]
                r.append(sum(l[n + "t"][j] * q[:, f.taps - 1 - j:q.shape[1] - j] for j in range(f.taps)))
            q = q8(dr(rms(r[0].view(B, N, f.koppen, f.qk)) * (1 + l["qn"]))); k = q8(dr(rms(r[1].view(B, N, f.kv_koppen, f.qk)) * (1 + l["kn"]))); v = q8(r[2].view(B, N, f.kv_koppen, f.v))
            if st: k = torch.cat([st["K"], k], 1); v = torch.cat([st["V"], v], 1)
            nw["K"], nw["V"] = k, v; nieuw[i] = nw; per = f.koppen // f.kv_koppen
            o = F.scaled_dot_product_attention(q.transpose(1, 2), k.transpose(1, 2).repeat_interleave(per, 1), v.transpose(1, 2).repeat_interleave(per, 1), attn_mask=mg if i in f.globaal else ml).transpose(1, 2).reshape(B, N, -1)
            o = self.mm(q8(o * torch.sigmoid(self.mm(h, l["gate"]))), l["uit"]); y = y + torch.sigmoid(l["ag"]) * rms(o) * (1 + l["post"])
            z = rms(y) * (1 + l["pre"]); n = f.hada; m = l["w1a"].shape[0]; con = 1 + torch.softmax(z @ l["cv"], -1) @ l["cu"]; kr = lambda t, a, c: (a.T @ t.reshape(B, N, m, -1) @ c).reshape(B, N, n)
            t = l["d2"] * con * kr(l["d1"] * F.pad(z, (0, n - f.d)), l["w1a"], l["w1b"])[..., self.p1] + l["b2"]
            t = kr(F.silu(t), l["w2a"], l["w2b"])[..., self.p2]; y = y + (l["d4"] * kr(l["d3"] * t, l["w3a"], l["w3b"]))[..., :f.d] - u
            post = 2 * torch.sigmoid(l["a_post"] * self.mm(nx, l["phi_post"]) + l["b_post"] - 4 * (1 - baan)); w = (l["a_res"] * self.mm(nx, l["phi_res"]) + l["b_res"]).view(B, N, b, b)
            x = SINK(w) @ x + post[..., None] * y[:, :, None]
        h = rms(x.mean(2)) * (1 + self.eind); return q8(h if alles else h[:, -1:]) @ self.emb.T, nieuw


@torch.jit.script
def sinkhorn(w):                                                        # 20 ronden delen door de som van rij en kolom; in 64 bits hoeft dat niet met logaritmen
    w = (w - w.amax((-1, -2), keepdim=True)).double().exp()
    for i in range(20):
        w = w / w.sum(-1, keepdim=True); w = w / w.sum(-2, keepdim=True)
    return w.float()


def dub(st, n): return {k: v if k == "n" else {a: b.expand(n, *b.shape[1:]) for a, b in v.items()} for k, v in st.items()}
def klaar():
    if D == "cuda": torch.cuda.synchronize()


@torch.inference_mode()
def kies(k, v, cache):                                                  # kop uit het geheugen, dan de vraag, dan alle keuzes tegelijk
    s = json.dumps(v["kop"])
    if s not in cache: cache[s] = k.stap(torch.tensor([v["kop"]], device=D))[1]
    a = v["kop"] + v["rest"]; z, st = k.stap(torch.tensor([a], device=D), cache[s]); e = z[0, 0].log_softmax(-1); L = max(map(len, v["keuzes"])); n = len(v["keuzes"])
    p = torch.tensor([x + [0] * (L - len(x)) for x in v["keuzes"]], device=D); m = torch.tensor([[j < len(x) for j in range(L)] for x in v["keuzes"]], device=D)
    y = k.stap(torch.cat([torch.tensor([a], device=D).expand(n, -1), p[:, :-1]], 1), dub(st, n), True)[0].log_softmax(-1)
    return (e[p[:, 0]] + (y.gather(-1, p[:, 1:, None])[..., 0] * m[:, 1:]).sum(-1)).float().cpu().numpy()


SINK = sinkhorn                                                         # op de RTX A400 iets sneller dan heen en weer naar de processor


if __name__ == "__main__":
    vr = json.load(open(sys.argv[2])); print(torch.cuda.get_device_name() if D == "cuda" else D, torch.__version__, flush=True)
    for d in [int(x) for x in sys.argv[3:]] or [20]:
        k = Kaart(sys.argv[1], d); cache = {}; t = []; goed = 0
        for v in vr[:4]: kies(k, v, cache)
        for v in vr[::max(1, len(vr) // 4)]: kies(k, v, cache)          # alle koppen in het geheugen en opgewarmd
        nul = {}
        for v in vr: v["s"] = None
        for v in vr:
            klaar(); a = time.perf_counter(); r = kies(k, v, cache); t.append(1e3 * (time.perf_counter() - a)); v["s"] = r
        kop = []
        for v in [vr[0], vr[-1]] * 5: klaar(); a = time.perf_counter(); kies(k, v, {}); kop.append(1e3 * (time.perf_counter() - a))
        for v in vr:
            if v["goed"] is None: nul.setdefault(v["lijst"], []).append(v["s"])
        ech = [v for v in vr if v["goed"] is not None]; ruw = sum(int(v["s"].argmax()) == v["goed"] for v in ech); ijk = sum(int((v["s"] - np.mean(nul[v["lijst"]], 0)).argmax()) == v["goed"] for v in ech)
        gelijk = sum(v["ruw_c"] == int(v["s"].argmax()) for v in ech if v.get("ruw_c") is not None) if d == 20 else None
        t = np.array(t); kop = np.array(kop); mem = torch.cuda.max_memory_allocated() / 2**20 if D == "cuda" else 0
        print(f"{d} lagen: beslissing mediaan {np.median(t):.1f} ms (p10 {np.percentile(t, 10):.1f}, p90 {np.percentile(t, 90):.1f}); met de lijst keuzes erbij {np.median(kop):.1f} ms; goed {ruw}/{len(ech)}, geijkt {ijk}/{len(ech)}; zelfde keuze als C {gelijk}; geheugen {mem:.0f} MB", flush=True)
