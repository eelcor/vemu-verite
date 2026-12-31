"""Het model van trit in torch, om te trainen: dezelfde regels als bitnet/ref.c, met ternaire gewichten en int8 ertussen (straight-through)."""
import importlib.util, math, os
import torch, torch.nn as nn, torch.nn.functional as F
_s = importlib.util.spec_from_file_location("trit_schrijver", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "bitnet", "toets.py")); trit_schrijver = importlib.util.module_from_spec(_s); _s.loader.exec_module(trit_schrijver)
D, KOPPEN, CTX, VOCAB = 384, 6, 256, 4096
FFN = [1536, 1502, 1438, 1374, 1456, 1515, 1535, 1536]                  # precies de breedtes waar het ontwerp op de kaart ruimte voor heeft


def door(x, y): return x + (y - x).detach()
def q8(x): s = 127 / x.detach().abs().amax(-1, keepdim=True).clamp(min=1e-5); return door(x, (x * s).round() / s)


class Tern(nn.Module):
    def __init__(self, i, u): super().__init__(); self.w = nn.Parameter(torch.randn(u, i) * .02)
    def schaal(self): return self.w.detach().abs().mean().clamp(min=1e-6)
    def trits(self): return (self.w.detach() / self.schaal()).round().clamp(-1, 1)
    def forward(self, x): return F.linear(q8(x), door(self.w, self.trits() * self.schaal()))


class Norm(nn.Module):
    def __init__(self, n, deler=None): super().__init__(); self.g = nn.Parameter(torch.ones(n)); self.f = (deler or n) / n
    def forward(self, x): return x * torch.rsqrt(x.square().mean(-1, keepdim=True) / self.f + 1e-5) * self.g


class Laag(nn.Module):
    def __init__(self, h):
        super().__init__(); self.q, self.k, self.v, self.o = (Tern(D, D) for _ in range(4)); self.op, self.neer = Tern(D, h), Tern(h, D)
        self.an, self.as_, self.fn, self.fs = Norm(D), Norm(D), Norm(D), Norm(h, max(FFN))

    def forward(self, x, c, s, uit):
        B, T, _ = x.shape; h = self.an(x); hd = D // KOPPEN; m = hd // 2
        q, k, v = (f(h).view(B, T, KOPPEN, hd).transpose(1, 2) for f in (self.q, self.k, self.v))
        dr = lambda z: torch.cat([z[..., :m] * c - z[..., m:] * s, z[..., :m] * s + z[..., m:] * c], -1)
        a = F.scaled_dot_product_attention(q8(dr(q)), q8(dr(k)), q8(v), is_causal=True).transpose(1, 2).reshape(B, T, D)
        x = x + F.dropout(self.o(self.as_(a)), uit, self.training); return x + F.dropout(self.neer(self.fs(F.relu(self.op(self.fn(x))).square())), uit, self.training)


class Trit(nn.Module):
    def __init__(self, uit=.1):
        super().__init__(); self.emb = nn.Parameter(torch.randn(VOCAB, D) * .02); self.l = nn.ModuleList(Laag(h) for h in FFN); self.eind = Norm(D); self.uit = uit; self.s = nn.Parameter(torch.tensor(math.log(.05)))
        w = torch.arange(CTX)[:, None] * 10000. ** (-2 * torch.arange(D // KOPPEN // 2) / (D // KOPPEN)); self.register_buffer("c", w.cos()); self.register_buffer("sn", w.sin())

    def tabel(self): return q8(self.emb)
    def forward(self, ids):                                             # -> laatste laag, na de eindnorm
        x = F.embedding(ids, self.tabel()); T = ids.shape[1]
        for l in self.l: x = l(x, self.c[:T], self.sn[:T], self.uit)
        return self.eind(x)
    def rij(self, h): return q8(h) * self.s.exp()                       # van omschrijving naar rij in de woordtabel


@torch.no_grad()
def schrijf(m, lijst, pad, keuzes=None):                                # keuzes: tensor [n, D], de rijen voor de keuzes
    m = m.cpu().float(); e = m.emb.clone()
    e[len(lijst.samen) + 257:] = 0
    s = e.abs().amax(1) / 127; g = [[round(v) for v in r] for r in (e / s.clamp(min=1e-12)[:, None]).tolist()]; s = s.tolist()
    if keuzes is not None:
        from woorden import EERSTE
        k = keuzes.cpu().float(); ks = k.abs().amax(1) / 127
        for i, r in enumerate((k / ks[:, None]).tolist()): g[EERSTE + i] = [round(v) for v in r]; s[EERSTE + i] = float(ks[i])
    d = dict(woorden=lijst.bytes, samen=[(a, b, 257 + i) for i, (a, b) in enumerate(lijst.samen)], d=D, lagen=len(FFN), koppen=KOPPEN, ffn=max(FFN), ctx=CTX, theta=10000., eps=1e-5, eos=0, emb=g, emb_s=s, norm=m.eind.g.tolist(), l=[])
    for l in m.l:
        t = lambda x: (x.trits().int().tolist(), float(x.schaal()))
        d["l"].append(dict(wq=t(l.q), wk=t(l.k), wv=t(l.v), wo=t(l.o), w_up=t(l.op), w_down=t(l.neer), attn_norm=l.an.g.tolist(), attn_sub_norm=l.as_.g.tolist(), ffn_norm=l.fn.g.tolist(), ffn_sub_norm=l.fs.g.tolist()))
    trit_schrijver.schrijf(d, pad)
