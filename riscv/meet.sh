#!/bin/sh
# Een meting: meet.sh <map> <elf> [opties]; stopt vanzelf na de timedemo en na hooguit 60 s.
H=$(dirname "$0"); D=$1; E=$2; shift 2
ELF=$E "$H/draai.sh" "$D" -stop "$@" +timedemo demo1 > "$D/log_$$" 2>&1 & P=$!
i=0; while kill -0 $P 2>/dev/null && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done
kill $P 2>/dev/null && echo "niet klaar na 60 s"
grep -E 'fps|per beeld|FOUT|Error|past niet|te veel|KLAAR' "$D/log_$$" || tail -5 "$D/log_$$"; rm -f "$D/log_$$"
