#!/usr/bin/env python3
"""Hoe goed kiest Needle 3? Kleine eigen proef: 2 x 40 opdrachten in huis en 2 x 32 berichten aan een loket, elk in het Engels en het Nederlands.
De vragen en de goede antwoorden zijn zelf bedacht, dus dit is een indruk, geen erkende meting.   proef.py [--denk] [opties voor needle]"""
import sys, json
from kies import Kern

HUIS = {"set_lights": "Turn the lights in a room on or off.", "set_thermostat": "Set the heating or cooling temperature.", "play_music": "Play a song, artist or playlist.",
        "set_alarm": "Set an alarm to wake up.", "get_weather": "Get the weather forecast.", "lock_door": "Lock or unlock a door.", "add_shopping_item": "Add an item to the shopping list.",
        "call_contact": "Call a person by phone.", "start_vacuum": "Start the robot vacuum cleaner.", "get_directions": "Get directions to a place."}
LOKET = {"passport_and_id": "Apply for or renew a passport or identity card.", "moving_house": "Report a change of address.", "waste_collection": "Questions about garbage, bins and recycling.",
         "parking": "Parking permits and parking fines.", "street_repair": "Report broken street lights, potholes or damaged pavement.", "local_taxes": "Questions about municipal taxes and payments.",
         "building_permit": "Permits to build or renovate.", "noise_complaint": "Complaints about noise or nuisance from neighbours."}
H = """set_lights|It's too dark in here|Het is hier veel te donker
set_lights|Switch off the lamp in the bedroom|Doe de lamp in de slaapkamer uit
set_lights|Turn on the kitchen lights|Doe het licht in de keuken aan
set_lights|All lights out please|Alle lichten uit graag
set_thermostat|I'm cold, make it warmer|Ik heb het koud, maak het eens warmer
set_thermostat|Set the heating to 20 degrees|Zet de verwarming op 20 graden
set_thermostat|It is way too hot in the living room|Het is veel te warm in de woonkamer
set_thermostat|Lower the temperature a bit|Zet de temperatuur wat lager
play_music|Put on something by The Beatles|Zet iets op van de Beatles
play_music|I want to hear some jazz|Ik wil graag wat jazz horen
play_music|Play my running playlist|Speel mijn hardlooplijst af
play_music|Can you play a Christmas song|Kun je een kerstliedje afspelen
set_alarm|Wake me at seven tomorrow|Maak me morgen om zeven uur wakker
set_alarm|I need to get up at 6:30|Ik moet om half zeven opstaan
set_alarm|Set an alarm for 8 o'clock|Zet de wekker op 8 uur
set_alarm|Don't let me sleep past nine|Laat me niet langer dan tot negen uur slapen
get_weather|Do I need an umbrella today?|Heb ik vandaag een paraplu nodig?
get_weather|Will it snow tomorrow?|Gaat het morgen sneeuwen?
get_weather|What's the forecast for this weekend?|Wat is de verwachting voor dit weekend?
get_weather|How warm is it going to be in Paris?|Hoe warm wordt het in Parijs?
lock_door|Is the front door closed? Lock it|Zit de voordeur dicht? Doe hem op slot
lock_door|Open the back door for the plumber|Doe de achterdeur open voor de loodgieter
lock_door|Lock everything, we're leaving|Doe alles op slot, we gaan weg
lock_door|Unlock the garage door|Haal de garagedeur van het slot
add_shopping_item|We're out of milk|De melk is op
add_shopping_item|Remind me to buy eggs|Herinner me eraan eieren te kopen
add_shopping_item|Put bread on the list|Zet brood op het lijstje
add_shopping_item|I need to get coffee at the supermarket|Ik moet koffie halen bij de supermarkt
call_contact|Phone my mother|Bel mijn moeder
call_contact|I want to talk to Peter|Ik wil Peter spreken
call_contact|Ring the dentist|Bel de tandarts op
call_contact|Get Anna on the line|Krijg Anna aan de lijn
start_vacuum|The floor is dirty|De vloer is vies
start_vacuum|Clean the living room floor|Maak de vloer van de woonkamer schoon
start_vacuum|Start hoovering|Begin maar met stofzuigen
start_vacuum|There are crumbs under the table|Er liggen kruimels onder de tafel
get_directions|How do I get to the station?|Hoe kom ik bij het station?
get_directions|Show me the way to the museum|Wijs me de weg naar het museum
get_directions|What's the fastest route to work?|Wat is de snelste route naar mijn werk?
get_directions|Navigate to the nearest petrol station|Navigeer naar het dichtstbijzijnde tankstation"""
L = """passport_and_id|My passport expires next month|Mijn paspoort verloopt volgende maand
passport_and_id|I lost my identity card|Ik ben mijn identiteitskaart kwijt
passport_and_id|What photo do I need for a new passport?|Welke foto heb ik nodig voor een nieuw paspoort?
passport_and_id|My daughter needs a travel document|Mijn dochter heeft een reisdocument nodig
moving_house|We are moving to another street in June|Wij verhuizen in juni naar een andere straat
moving_house|How do I pass on my new address?|Hoe geef ik mijn nieuwe adres door?
moving_house|I will be living with my girlfriend from Monday|Ik ga vanaf maandag bij mijn vriendin wonen
moving_house|Our family got a new home, who do I tell?|Ons gezin heeft een nieuw huis, bij wie meld ik dat?
waste_collection|When is the paper bin emptied?|Wanneer wordt de papierbak geleegd?
waste_collection|Where can I take an old sofa?|Waar kan ik een oude bank naartoe brengen?
waste_collection|My green container was not collected|Mijn groene container is niet opgehaald
waste_collection|Does plastic go with the rest?|Mag plastic bij het restafval?
parking|I got a fine but I had paid|Ik heb een boete gekregen, maar ik had betaald
parking|Can my visitors leave their car in my street?|Kunnen mijn bezoekers hun auto in mijn straat zetten?
parking|I want a permit for my second car|Ik wil een vergunning voor mijn tweede auto
parking|What does it cost to leave the car in the centre?|Wat kost het om de auto in het centrum neer te zetten?
street_repair|The street light in front of my house is broken|De lantaarnpaal voor mijn huis is kapot
street_repair|There is a big hole in the road|Er zit een groot gat in de weg
street_repair|I tripped over a loose paving stone|Ik ben gestruikeld over een losse stoeptegel
street_repair|The traffic sign on the corner has fallen over|Het verkeersbord op de hoek is omgevallen
local_taxes|I cannot pay the assessment in one go|Ik kan de aanslag niet in een keer betalen
local_taxes|Why did my property tax go up?|Waarom is mijn onroerendezaakbelasting omhoog gegaan?
local_taxes|I want to object to the value of my house|Ik wil bezwaar maken tegen de WOZ-waarde van mijn huis
local_taxes|Do I have to pay tax for my dog?|Moet ik belasting betalen voor mijn hond?
building_permit|May I put a dormer on my roof?|Mag ik een dakkapel op mijn dak zetten?
building_permit|I want to extend my kitchen|Ik wil mijn keuken uitbouwen
building_permit|Do I need permission for a shed in the garden?|Heb ik toestemming nodig voor een schuur in de tuin?
building_permit|We want to remove a load-bearing wall|Wij willen een dragende muur weghalen
noise_complaint|The people next door play loud music every night|De buren draaien elke avond harde muziek
noise_complaint|I can't sleep because of the bar across the street|Ik kan niet slapen door het cafe aan de overkant
noise_complaint|A dog has been barking all day|Er blaft al de hele dag een hond
noise_complaint|Youngsters are shouting under my window|Er staan jongeren onder mijn raam te schreeuwen"""
VRAGEN = [(s, k, en, nl) for s, t in (("huis", H), ("loket", L)) for k, en, nl in (r.split("|") for r in t.split("\n"))]


def meet(kern, denk=False, ijk=False):
    uit = []
    for taal in (0, 1):
        for set_, goed, *t in VRAGEN:
            r = kern.kies(t[taal], HUIS if set_ == "huis" else LOKET, denk, ijk)
            k = max(r, key=r.get); uit.append((set_, "en nl".split()[taal], t[taal], goed, k, r[k], kern.teller))
    return uit


if __name__ == "__main__":
    a = sys.argv[1:]; denk = "--denk" in a; stil = "--stil" in a; ijk = "--ijk" in a; a = [x for x in a if x not in ("--denk", "--ijk", "--stil")]
    k = Kern(*a); u = meet(k, denk, ijk)
    for r in u:
        if r[3] != r[4] and not stil: print(f"  fout: {r[2]!r}: {r[4]} ({100 * r[5]:.0f}%), moest {r[3]} zijn")
    t = {(s, l): [x[3] == x[4] for x in u if x[:2] == (s, l)] for s in ("huis", "loket") for l in ("en", "nl")}
    zeker = [x[3] == x[4] for x in u if x[5] >= .8]
    print(" ".join(a) or "20 lagen", "met uitleg" if denk else "", "geijkt" if ijk else "", " ".join(f"{s} {l} {sum(v)}/{len(v)}" for (s, l), v in t.items()), f"samen {sum(x[3] == x[4] for x in u)}/{len(u)}",
          f"| bij 80% of meer zeker: {sum(zeker)}/{len(zeker)} |", " ".join(k._("p")))
