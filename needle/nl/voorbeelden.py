#!/usr/bin/env python3
"""Laat een groter taalmodel (OpenAI-achtige server) Nederlandse voorbeelden schrijven: lijsten met keuzes, en berichten bij elke keuze.
    voorbeelden.py http://localhost:8000 MODEL uit.jsonl [--tegelijk 6] [--per 45]
Gaat verder waar het gebleven was. Wacht zolang iemand anders de server gebruikt (vLLM: num_requests_running), en zolang het bestand PAUZE bestaat."""
import json, os, re, sys, threading, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
URL, MODEL, UIT = sys.argv[1:4]; opt = dict(zip(sys.argv[4::2], sys.argv[5::2])); TEGELIJK = int(opt.get("--tegelijk", 6)); PER = int(opt.get("--per", 45))
THEMAS = """bibliotheek;huisartsenpraktijk;tandarts;ziekenhuis, polikliniek;apotheek;basisschool, berichten van ouders;middelbare school;universiteit, studentenzaken;kinderopvang;webwinkel klantenservice;pakketbezorger;supermarkt;restaurant reserveringen;hotel receptie;reisbureau;luchtvaartmaatschappij;treinvervoer;busmaatschappij;taxi;fietsenwinkel en reparatie;autogarage;autoverhuur;bank;verzekeraar;hypotheekadviseur;belastingadviseur;boekhouder;energieleverancier;waterbedrijf;internetprovider;mobiele telefoon abonnement;computerhulp op kantoor;personeelszaken van een bedrijf;uitzendbureau;woningcorporatie huurders;makelaar;vereniging van eigenaren;verhuisbedrijf;aannemer en klussenbedrijf;loodgieter;elektricien;schilder;tuincentrum;hovenier;dierenarts;dierenasiel;sportschool;voetbalvereniging;zwembad;theater kaartverkoop;museum;bioscoop;muziekschool;camping;pretpark;kerk en vrijwilligers;voedselbank;wijkcentrum;politie, geen spoed;brandweer voorlichting;rechtsbijstand;notaris;uitvaartverzorger;kapper;schoonheidssalon;kledingwinkel;meubelzaak;elektronicawinkel;boekhandel;krant, abonnees en lezers;omroep, kijkersreacties;app met kookrecepten;persoonlijke assistent op de telefoon, agenda en berichten;spraakbediening in de auto;muziekapp opdrachten;tv en streaming opdrachten;foto-app opdrachten;notities en taken app;fitness-app;taalcursus-app;spelcomputer hulp;fabriek, meldingen van storingen;magazijn;boerderij;schoonmaakbedrijf;beveiligingsbedrijf;evenement organisatie;drukkerij;softwarebedrijf, meldingen van gebruikers;webwinkel voor verkopers;tweedehands marktplaats;ziekteverzuim en arbodienst;thuiszorg;verpleeghuis familie;psycholoog praktijk;fysiotherapie;opticien;waterschap;provincie;natuurorganisatie;nieuwsartikelen indelen op onderwerp;stemming van een klantreactie;soort zin of bedoeling in een gesprek;soort vraag in een quiz;emotie in een dagboekzin;dringendheid van een bericht""".split(";")
STIJL = ["zoals gewone mensen ze typen: kort en rommelig", "zoals mensen ze hardop zeggen", "netjes geschreven, soms twee zinnen", "waarbij de bedoeling alleen indirect blijkt en geen woord uit de keuze voorkomt", "met concrete namen, plaatsen, dagen of bedragen erin", "heel kort, hoogstens zes woorden", "als verhaaltje: eerst wat er gebeurd is, dan pas de vraag"]
from vast import VAST
slot = threading.Lock(); bezig = 0


def druk():
    try:
        t = urllib.request.urlopen(URL + "/metrics", timeout=10).read().decode(); return sum(float(x) for x in re.findall(r"^vllm:num_requests_(?:running|waiting)\{[^}]*\} ([\d.e+]+)", t, re.M))
    except OSError: return 1e9                                          # server weg: ook wachten


def vraag(tekst, n):
    global bezig
    for poging in range(4):
        while True:
            with slot:
                if not os.path.exists("PAUZE") and druk() <= bezig: bezig += 1; break                    # meer dan onze eigen vragen: iemand anders is aan de beurt
            time.sleep(5)
        try:
            r = urllib.request.Request(URL + "/v1/chat/completions", json.dumps(dict(model=MODEL, messages=[dict(role="user", content=tekst)], max_tokens=n, temperature=.95, chat_template_kwargs=dict(enable_thinking=False))).encode(), {"Content-Type": "application/json"})
            return json.load(urllib.request.urlopen(r, timeout=180))["choices"][0]["message"]["content"] or ""
        except (OSError, ValueError, KeyError) as e: print("fout:", e, flush=True); time.sleep(10)
        finally:
            with slot: bezig -= 1
    return ""


def schrijf(o):
    with slot: f.write(json.dumps(o, ensure_ascii=False) + "\n"); f.flush()


def lijst(naam, thema, deel):
    if (naam, "lijst") in er: return er[naam, "lijst"]
    hoek = ["de meest gewone situaties", "minder voor de hand liggende situaties, dus niet de standaardkeuzes"][deel]
    for _ in range(4):
        t = vraag(f"Onderwerp: {thema}. Een computer moet korte Nederlandse berichten of opdrachten verdelen over 8 keuzes. Bedenk 8 keuzes die elkaar niet overlappen, voor {hoek}. Geef alleen 8 regels in de vorm: naam_van_keuze: omschrijving in een korte zin.", 500)
        k = {a.strip().lower(): b.strip() for a, b in re.findall(r"^[\s\-*\d.]*`?([A-Za-z_\u00c0-\u00ff ]{3,40})`?:\s*(.{8,160})$", t, re.M)}
        if 6 <= len(k) <= 10: schrijf(dict(lijst=naam, thema=thema, keuzes=k)); return k
    return {}


def berichten(naam, thema, k, om, beurt, anders):
    if (naam, k, beurt) in er: return
    t = vraag(f"Onderwerp: {thema}. Schrijf 15 onderling heel verschillende Nederlandse berichten die horen bij de keuze \"{k}\" ({om}) en duidelijk niet bij: {', '.join(anders)}. Schrijf ze {STIJL[beurt % len(STIJL)]}. Wissel af tussen vragen, opdrachten, klachten en mededelingen. Een bericht per regel, zonder nummers, aanhalingstekens of uitleg.", 700)
    r = [re.sub(r"^[\s\-*\u2022]*(\d+[.)])?\s*", "", x).strip(" \"'\u201c\u201d") for x in t.split("\n")]; r = [x for x in r if 5 <= len(x) <= 220 and not re.search(r"Nederlandse berichten|\bmessages\b|naam_van|^Onderwerp", x)][:15]
    if r: schrijf(dict(lijst=naam, keuze=k, beurt=beurt, berichten=r))


er = {}
try:
    for r in open(UIT):
        o = json.loads(r)
        if "keuzes" in o: er[o["lijst"], "lijst"] = o["keuzes"]
        else: er[o["lijst"], o["keuze"], o["beurt"]] = 1
except OSError: pass
f = open(UIT, "a"); a0 = time.time()
with ThreadPoolExecutor(TEGELIJK) as p:
    L = [(n, t, ks, 12) for n, (t, ks) in VAST.items()]
    for n, (t, ks) in VAST.items():
        if (n, "lijst") not in er: schrijf(dict(lijst=n, thema=t, keuzes=ks))
    namen = [(f"{t} / {d}", t, d) for d in (0, 1) for t in THEMAS]
    L += [(n, t, ks, PER // 15) for (n, t, _), ks in zip(namen, p.map(lambda x: lijst(*x), namen)) if ks]
    print(len(L), "lijsten", round(time.time() - a0), "s", flush=True)
    W = [(n, t, k, om, b, [x for x in ks if x != k]) for b in range(12) for n, t, ks, m in L if b < m for k, om in ks.items()]
    for i, _ in enumerate(p.map(lambda w: berichten(*w), W), 1):
        if i % 50 == 0: print(i, "van", len(W), round(time.time() - a0), "s", flush=True)
print("klaar", flush=True)
