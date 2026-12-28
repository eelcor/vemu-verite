"""uc_plan - zet een blok Vérité-instructies in een snellere volgorde, zonder het rekenwerk te veranderen.

Een blok is code zonder sprongen, afgesloten met "jmprl" en een vertragingsslot. De planner haalt de lege
instructies weg, houdt elke afhankelijkheid en elke wachtregel aan en vult de wachtplekken met werk dat toch
moest gebeuren. Bevat geen code van Rendition: hij werkt op het bestand dat je hem geeft.

Wachtregels [S] 2.2-2.4 (aantal instructies tussen maker en gebruiker):
  vermenigvuldigen 1 (vectorvorm: even register 0, oneven 1), seedsr 2, overige ALU-instructies 0.
Extra volgorde: drawctl, dan spr, dan de schaduwregisters %128-%175, dan tri. seedsr blijft onderling op volgorde
(zet ook Seed en Scale). De chip wacht zelf op een te vroeg gebruikt resultaat
(de lijnroutines rekenen daarop); de wachttijden kosten dus tijd, geen juistheid. De planner blijft er toch buiten. De eerste instructie blijft staan: die ligt in het vertragingsslot van de sprong ervoor.
s0-s2 wijzen in de driehoekcode naar %176, %192 of %208 (gezet door sort); welke is hier niet bekend, dus alle drie.
"""
import random

CONST = set(range(32)) | {56, 57}


def regs(i, pair):
    if i in CONST:
        return set()
    if 64 <= i < 112:
        r = {b + (i & 15) for b in (176, 192, 208)}
    elif i >= 128:
        r = {i}
    else:
        raise ValueError("register %%%d kan de planner niet aan" % i)
    return {q & ~1 for q in r} | {q | 1 for q in r} if pair else r


def decode(w):
    """(gelezen, {geschreven: wachttijd}, eerder-dan-kenmerken) van één instructie."""
    op, d, s2, s1 = w >> 24, w >> 16 & 255, w >> 8 & 255, w & 255
    if op in (0x76, 0x77):
        if d == 40:
            return set(), {}, "drawctl"
        rd, wr = set(), {r: 0 for r in regs(d, 0)}
    elif op == 0x4F:
        return regs(s2, 0), {}, "spr"
    elif op == 0x42:
        return regs(s2, 0), {r: 2 for r in regs(d, 0)}, "seed"
    elif op == 0x52:
        rd, wr = regs(s1, 0), {r: 0 for r in regs(d, 0)}
    elif op < 0x3E and op & 15 < 14:
        vorm, mul = op >> 4, op & 15 >= 8
        vec = vorm >= 2
        rd = regs(s2, vec) | (set() if vorm == 0 else regs(s1, vorm == 2))
        wr = {r: int(mul and (not vec or r & 1)) for r in regs(d, vec)}
    else:
        raise ValueError("instructie %08x kan de planner niet aan" % w)
    return rd, wr, "schaduw" if any(128 <= r < 176 for r in wr) else ""


def randen(ws):
    """Afhankelijkheden als {(i, j): minimale afstand}, i voor j in de oorspronkelijke volgorde."""
    ds, e = [decode(w) for w in ws], {}
    for j, (rj, wj, kj) in enumerate(ds):
        for i in range(j):
            ri, wi, ki = ds[i]
            a = [1 + wi[r] for r in wi if r in rj or r in wj]          # lezen of overschrijven na schrijven
            if ri & set(wj):
                a.append(1)                                            # schrijven na lezen
            if ki and kj and (ki == kj != "schaduw" or {ki, kj} & {"drawctl", "spr"} and "seed" not in (ki, kj)):
                a.append(1)
            if a:
                e[i, j] = max(a)
    return e


def fouten(ws):
    """Overtreden wachttijden in een blok zoals het er staat (lege plekken tellen mee als plaats)."""
    pl = [k for k, w in enumerate(ws) if w]
    return [(pl[i], pl[j]) for (i, j), a in randen([ws[k] for k in pl]).items() if pl[j] - pl[i] < a]


def staart(ws):
    """Aantal plaatsen vanaf de eerste schrijfactie die op de driehoeksengine moet wachten."""
    return len(ws) - next((k for k, w in enumerate(ws) if w and decode(w)[2] in ("drawctl", "spr", "schaduw")), len(ws))


def cycli(ws):
    """Cycli voor het blok als de driehoeksengine vrij is: één per plaats, plus wachten op een te vroeg gebruikt resultaat."""
    pl = [k for k, w in enumerate(ws) if w]
    voor, t, klaar = {}, -1, {}
    for (i, j), a in randen([ws[k] for k in pl]).items():
        voor.setdefault(pl[j], []).append((pl[i], a))
    for k in range(len(ws)):
        t = max([t + 1] + [klaar[i] + a for i, a in voor.get(k, ())])
        klaar[k] = t
    return t + 1


def plan(ws, pogingen=400):
    """Geeft een nieuw blok met dezelfde instructies; nooit trager dan het oude, ook niet als de driehoeksengine bezet is."""
    kaal = [w for w in ws if w]
    n, e, rng = len(kaal), randen(kaal), random.Random(1)
    engine = [decode(w)[2] in ("drawctl", "spr", "schaduw") for w in kaal]
    best = list(ws)
    maat = lambda u: (cycli(u), staart(u))
    beste, grens = maat(best), staart(best)
    for poging in range(pogingen):
        # om en om van voren en van achteren plannen; van achteren schuift het engine-werk vanzelf naar het eind
        terug = poging & 1
        eis, na = [[] for _ in kaal], [[] for _ in kaal]
        for (i, j), a in e.items():
            if terug:
                i, j = j, i
            eis[j].append((i, a)); na[i].append((j, a))
        pad = [0] * n
        for i in (range(n) if terug else reversed(range(n))):
            pad[i] = max([a + pad[j] for j, a in na[i]], default=0)
        ruis = [rng.random() * (poging // 2 % 6) for _ in kaal]
        plek, uit = ({}, []) if terug else ({0: 0}, [kaal[0]])
        while len(plek) < n and len(uit) <= len(best):
            t = len(uit)
            kan = [j for j in range(n) if j not in plek and all(i in plek and t - plek[i] >= a for i, a in eis[j])
                   and (j or len(plek) == n - 1)]
            if kan:
                j = min(kan, key=lambda j: (engine[j] != terug, -pad[j] - ruis[j], j))
                plek[j] = t; uit.append(kaal[j])
            else:
                uit.append(0)
        if len(plek) < n:
            continue
        if terug:
            uit.reverse()
        if len(uit) <= len(ws) and staart(uit) <= grens and maat(uit) < beste:
            best, beste = uit, maat(uit)
            if beste == (n, sum(engine)):                              # korter kan niet
                break
    return best


def patch_blokken(lees, adressen):
    """{adres: woord} voor alle blokken; lees(adres) geeft het oorspronkelijke woord."""
    uit = {}
    for a in adressen:
        ws, k = [], a
        while lees(k) >> 24 != 0x6F:
            ws.append(lees(k)); k += 4
        nieuw = plan(ws)
        assert sorted(w for w in nieuw if w) == sorted(w for w in ws if w) and not fouten(nieuw) and nieuw[0] == ws[0]
        nieuw += [lees(k), lees(k + 4)]
        nieuw += [0] * (len(ws) + 2 - len(nieuw))                      # onbereikbaar na de terugsprong
        uit.update((a + 4 * i, w) for i, w in enumerate(nieuw))
    return uit
