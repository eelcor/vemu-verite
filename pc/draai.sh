#!/bin/bash
# Quartus weigert soms bij het starten ("Cannot identify the client"): dan even later opnieuw. Andere fouten stoppen meteen.
# Soms blijft hij daar hangen. Een hangende Quartus gebruikt nog ongeveer 4% rekentijd; een werkende minstens een hele kern.
# Blijft een stap 2 minuten onder de 20% en groeit het logboek niet, dan stopt de hele procesgroep en begint de stap opnieuw.
Q=${QUARTUS:-$(dirname "$(command -v quartus_syn)")}; GEDULD=${GEDULD:-12}
tijd() { ps -o pid= -s $1 | while read p; do awk '{print $14+$15}' /proc/$p/stat 2>/dev/null; done | awk '{s+=$1} END {print s+0}'; }
doe() { log=$1; shift
  for poging in $(seq 1 40); do
    setsid nice "$@" > $log 2>&1 & pid=$!; stil=0; hing=0; sleep 1; t0=$(tijd $pid); g0=0
    while kill -0 $pid 2>/dev/null; do sleep 10; t=$(tijd $pid); g=$(stat -c %s $log)
      if [ $((t-t0)) -lt 200 ] && [ $g = $g0 ]; then stil=$((stil+1)); else stil=0; fi; t0=$t; g0=$g
      if [ $stil -ge $GEDULD ]; then hing=1; echo "$(date +%T) $log hing (poging $poging)" >> stand.txt; kill -- -$pid; sleep 3; kill -9 -- -$pid 2>/dev/null; fi; done
    wait $pid; r=$?; [ $hing = 1 ] || grep -q "verify_token(token) : Cannot identify the client" $log || break; sleep 2; done
  echo "$(date +%T) $log $r (poging $poging)" >> stand.txt; return $r; }
doe syn.log $Q/quartus_syn verite_1768 && doe fit.log $Q/quartus_fit verite_1768 && doe sta.log $Q/quartus_sta verite_1768 && doe asm.log $Q/quartus_asm verite_1768 && doe cpf.log $Q/quartus_cpf -c uit/verite_1768.sof uit/verite_1768.rbf
echo KLAAR >> stand.txt
