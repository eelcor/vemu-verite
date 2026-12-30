#!/bin/bash
# Voert één stap van Quartus uit en let op of hij nog leeft:  bewaakt.sh <logboek> <programma> [opties ...]     (Linux)
#
# Quartus en zijn hulpprogramma's (ook qsys-generate en ip-deploy) blijven hier soms bij het starten hangen, of weigeren met "Cannot identify the client".
# - Hangen: GEDULD keer 10 seconden (standaard 12, dus 2 minuten) onder 20% rekentijd en geen nieuw logboek. Dan stopt de hele procesgroep en begint de stap opnieuw,
#   hooguit HANGERS keer (standaard 8).
# - Weigeren: na 2 seconden opnieuw, hooguit 40 keer. Elke andere fout telt meteen.
# In de huidige map komt stand.txt (een regel per gebeurtenis; MISLUKT als het opgegeven is) en hartslag (elke 10 seconden: tijd, stap, hoe lang hij al stil is).
# tools/bouwwacht.sh kijkt daar van een andere machine naar.
log=$1; shift; GEDULD=${GEDULD:-12}; HANGERS=${HANGERS:-8}; TIK=${TIK:-10}; hangers=0; pid=
tijd() { ps -o pid= -s $1 | while read p; do awk '{print $14+$15}' /proc/$p/stat 2>/dev/null; done | awk '{s+=$1} END {print s+0}'; }
stop() { kill -- -$pid 2>/dev/null; sleep 3; kill -9 -- -$pid 2>/dev/null; }
trap '[ -n "$pid" ] && stop; echo "$(date +%T) $log afgebroken" >> stand.txt; exit 143' TERM INT
for poging in $(seq 1 40); do
  setsid nice "$@" > "$log" 2>&1 & pid=$!; stil=0; hing=0; sleep 1; t0=$(tijd $pid); g0=0; r=1
  while kill -0 $pid 2>/dev/null; do
    echo "$(date +%s) $log poging $poging, $((stil * TIK)) s stil" > hartslag; sleep $TIK & wait $!
    t=$(tijd $pid); g=$(stat -c %s "$log")
    if [ $((t - t0)) -lt $((20 * TIK)) ] && [ $g = $g0 ]; then stil=$((stil + 1)); else stil=0; fi; t0=$t; g0=$g
    if [ $stil -ge $GEDULD ]; then hing=1; hangers=$((hangers + 1)); echo "$(date +%T) $log hing (poging $poging)" >> stand.txt; stop; fi
  done
  wait $pid; r=$?; pid=
  if [ $hing = 1 ]; then r=124; [ $hangers -ge $HANGERS ] && break
  else grep -q "verify_token(token) : Cannot identify the client" "$log" || break; fi
  sleep 2
done
echo "$(date +%T) $log $r (poging $poging)" >> stand.txt; [ $r = 0 ] || echo "MISLUKT $log" >> stand.txt; exit $r
