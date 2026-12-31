#!/usr/bin/env python3
"""Toets zonder gegevens of download: torch tegen de gehele C-versie van trit, de woordenlijst, en of leren werkt.   toets_nl.py"""
import json, os, random, subprocess, sys, tempfile
import numpy as np, torch
import model, woorden, beslis, gewoon
HIER = os.path.dirname(os.path.abspath(__file__)); B = os.path.join(HIER, "..", "..", "bitnet"); fout = 0
def goed(n, ok, x=""):
    global fout; fout += not ok; print(f"  {'goed' if ok else 'FOUT'}  {n} {x}", flush=True)

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as t:
        beslis.TRIT = t + "/trit"; subprocess.run(["cc", "-std=c99", "-O2", "-o", beslis.TRIT, B + "/trit.c", B + "/kern.c", B + "/ref.c", "-lm"], check=True)
        r = random.Random(3); w = "de het een lamp fiets boek trein water brood deur kat hond huis straat rekening pakket caf\u00e9 dokter school kind bus film muziek tuin boom".split(); L = []
        for i in range(20):
            ks = {f"keuze_{i}_{j}": "gaat over " + " ".join(r.sample(w, 2)) for j in range(6)}; L.append(dict(lijst=f"t{i} / 0", thema="x", keuzes=ks))
            L += [dict(lijst=f"t{i} / 0", keuze=k, beurt=0, berichten=["ik wil " + " ".join(r.sample(w, 2) + o.split()[2:]) for _ in range(12)]) for k, o in ks.items()]
        open(t + "/d.jsonl", "w").write("\n".join(json.dumps(x) for x in L)); u = subprocess.run([sys.executable, HIER + "/leer.py", t + "/d.jsonl", t + "/m.pt", "--stappen", "100"], capture_output=True, text=True); s = u.stdout.strip().split("\n")[-1]
        goed("leren werkt op een eenvoudige proef", u.returncode == 0 and float(s.split("nieuwe lijsten")[1].strip(" %")) > 60, s[-70:] + u.stderr[-300:])
        m, W = beslis.laad(t + "/m.pt"); ks = {"a": "gaat over fiets water", "b": "gaat over kat trein"}; beslis.maak(m, W, ks, t + "/k.trit"); tekst = "ik wil brood, \u00e9\u00e9n kat en 12 treinen bij het caf\u00e9"; ids = W.naar(tekst)
        u = subprocess.run([beslis.TRIT, t + "/k.trit", "--begin", tekst, "--woorden", "1"], capture_output=True, text=True).stdout.split(); goed("woordenlijst: gelijk aan trit.c", [int(x) for x in u] == ids); goed("woordenlijst: heen en terug", b"".join(W.bytes[i] for i in ids).decode() == tekst)
        with torch.no_grad(): h = m(torch.tensor([[0] + ids + [0]]))[0]; o = m.rij(torch.stack([m(torch.tensor([[0] + W.naar(woorden.omschrijf(k, x)) + [0]]))[0, -1] for k, x in ks.items()])); z = torch.cat([h @ m.tabel()[:257 + len(W.samen)].T, h @ o.T], 1).numpy()
        y = np.array([l.split() for l in subprocess.run([beslis.TRIT, t + "/k.trit", "--logits", ",".join(map(str, [0] + ids + [0]))], capture_output=True, text=True).stdout.strip().split("\n")], float); y = np.concatenate([y[:, :257 + len(W.samen)], y[:, woorden.EERSTE:woorden.EERSTE + 2]], 1); c0 = y.copy(); c0[:, -2:] /= beslis.GROOT
        c = ((c0 * z).sum(1) / np.linalg.norm(c0, axis=1) / np.linalg.norm(z, axis=1)).min(); goed("torch gelijk aan de gehele C-versie", c > .9995, f"(cosinus minstens {c:.6f})"); goed("de rijen van de keuzes kloppen", abs(y[-1, -2:] / beslis.GROOT - z[-1, -2:]).max() < .04 * abs(z[-1]).max())
        wv = {x: np.random.default_rng(i).normal(size=1024) for i, x in enumerate(w)}; T = sorted({" ".join(r.sample(w, r.randint(3, 6))) for _ in range(3000)}, key=lambda x: (len(x), x)); V = np.array([sum(wv[x] for x in z.split()) for z in T]); V /= np.linalg.norm(V, axis=1, keepdims=True)
        open(t + "/g.txt", "w").write("\n".join(T) + "\n"); np.save(t + "/g.npy", V.astype(np.float16)); opdracht = [sys.executable, HIER + "/nadoen.py", t + "/g", t + "/d.jsonl", t + "/b.pt", "--b", "64", "--meet", "50"]
        u = subprocess.run(opdracht + ["--stappen", "150"], capture_output=True, text=True); q = [float(l.split("richting")[1].split()[0]) for l in u.stdout.split("\n") if "richting" in l]; goed("nadoen: de vectoren komen dichter bij de leraar", u.returncode == 0 and len(q) == 3 and q[-1] < .75 * q[0], str(q) + u.stderr[-300:])
        u = subprocess.run(opdracht + ["--stappen", "200", "--verder"], capture_output=True, text=True); v = [float(l.split("richting")[1].split()[0]) for l in u.stdout.split("\n") if "richting" in l]; goed("nadoen: verder na afbreken", u.returncode == 0 and len(v) == 1 and v[0] < 1.2 * q[-1], str(v) + u.stderr[-300:])
        u = subprocess.run([sys.executable, HIER + "/leer.py", t + "/d.jsonl", t + "/m2.pt", "--stappen", "20", "--start", t + "/b.pt"], capture_output=True, text=True); goed("leren kiezen gaat verder met dat model", u.returncode == 0 and os.path.exists(t + "/m2.pt"), u.stderr[-300:])
        goed("de zeef houdt toetsvragen tegen", gewoon.lijkt(" ".join(sorted(gewoon.V[0][0]))) and not gewoon.lijkt("zeven paarse olifanten dansen zwijgend rond middernacht"))
        n = os.path.getsize(t + "/k.trit"); goed("de breedtes passen in het ontwerp op de kaart", model.FFN == [1536, 1502, 1438, 1374, 1456, 1515, 1535, 1536] and (model.D, model.CTX, model.VOCAB) == (384, 256, 4096), f"({n} bytes)")
    print(f"{fout} fout"); sys.exit(fout > 0)
