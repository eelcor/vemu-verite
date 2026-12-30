#!/bin/sh
# Wacht op een bouw op een andere machine en slaat zelf alarm:  bouwwacht.sh <machine> <map> [map ...]
# Stopt met 0 als alle bouwen klaar zijn, en met 1 zodra er een mislukt, niet begint of geen teken van leven meer geeft (hartslag van pc/bewaakt.sh
# ouder dan 3 minuten, of 3 minuten geen verbinding). Zo valt ook op dat de bewaking zelf gestopt is.
M=$1; shift; mis=0; T=${ALARM:-180}; TIK=${TIK:-20}
while :; do
  u=$(ssh -q -o BatchMode=yes -o ClearAllForwardings=yes -o ConnectTimeout=10 "$M" 'T='$T'; nu=$(date +%s); for d in '"$*"'; do
    if grep -q "^MISLUKT" $d/stand.txt 2>/dev/null; then echo "ALARM $d: $(grep "^MISLUKT" $d/stand.txt | head -1)"; continue; fi
    if grep -q "^KLAAR" $d/stand.txt 2>/dev/null; then echo "KLAAR $d"; continue; fi
    h=$(cut -d" " -f1 $d/hartslag 2>/dev/null); [ -n "$h" ] || h=$(stat -c %Y $d 2>/dev/null) || { echo "ALARM $d: de map bestaat niet"; continue; }
    if [ $((nu - h)) -gt $T ]; then echo "ALARM $d: al $((nu - h)) s geen teken van leven ($(cut -d" " -f2- $d/hartslag 2>/dev/null))"; else echo "BEZIG $d"; fi; done') || u=
  if [ -z "$u" ]; then mis=$((mis + TIK)); [ $mis -gt $T ] && { echo "ALARM: $M is niet te bereiken"; exit 1; }
  else mis=0; echo "$u" | grep "^ALARM" && exit 1; echo "$u" | grep -q "^BEZIG" || { echo "$u"; exit 0; }; fi
  sleep $TIK
done
