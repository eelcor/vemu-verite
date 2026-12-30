#!/bin/bash
# Toetst pc/bewaakt.sh met namaakstappen (alleen Linux, ongeveer 30 seconden): bewaakt_test.sh
W="$(dirname "$(readlink -f "$0")")/../pc/bewaakt.sh"; D=$(mktemp -d); export TIK=1 GEDULD=4 HANGERS=2; fout=0
mkdir $D/{goed,stuk,hangt,eens,weiger,traag,kind}
echo 'exit 0' > $D/goed/s; echo 'exit 7' > $D/stuk/s; echo 'sleep 500' > $D/hangt/s
echo '[ -f al ] && exit 0; touch al; sleep 500' > $D/eens/s                                     # hangt alleen de eerste keer
echo '[ -f al ] && exit 0; touch al; echo "verify_token(token) : Cannot identify the client"; exit 3' > $D/weiger/s
echo 'for i in 1 2 3 4 5 6 7 8 9; do echo $i; sleep 1; done' > $D/traag/s                      # rekent niet, maar schrijft wel: niet stoppen
echo 'sh -c "sleep 501" & wait' > $D/kind/s                                                    # het kind moet ook weg
for d in $D/*; do (cd $d; bash $W log bash ./s; echo $? > code) & done; wait
klopt() { if [ "$(cat $D/$1/code)" = $2 ] && [ $(grep -c hing $D/$1/stand.txt) = $3 ] && [ $(grep -c MISLUKT $D/$1/stand.txt) = $4 ]; then echo "goed $1"; else echo "FOUT $1: $(cat $D/$1/code) $(cat $D/$1/stand.txt)"; fout=1; fi; }
klopt goed 0 0 0; klopt stuk 7 0 1; klopt hangt 124 2 1; klopt eens 0 1 0; klopt weiger 0 0 0; klopt traag 0 0 0; klopt kind 124 2 1
pgrep -f "sleep 501" > /dev/null && { echo "FOUT: een kind leeft nog"; fout=1; }
rm -r "$D"; exit $fout
