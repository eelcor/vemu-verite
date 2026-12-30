#!/bin/bash
# Bouwt een Quartus-project in de huidige map, elke stap bewaakt (zie bewaakt.sh):  draai.sh [project, standaard verite_1768] [tot: sta of cpf]
Q=${QUARTUS:-$(dirname "$(command -v quartus_syn)")}; W="$(dirname "$(readlink -f "$0")")/bewaakt.sh"; P=${1:-verite_1768}
doe() { bash "$W" "$@"; }
doe syn.log $Q/quartus_syn $P && doe fit.log $Q/quartus_fit $P && doe sta.log $Q/quartus_sta $P &&
  { [ "$2" = sta ] || { doe asm.log $Q/quartus_asm $P && doe cpf.log $Q/quartus_cpf -c uit/$P.sof uit/$P.rbf; }; }
echo KLAAR >> stand.txt
