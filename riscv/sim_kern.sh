#!/bin/sh
# Bouwt de testbank rond een kern: sim_kern.sh VexiiRiscv.v uitvoermap (Verilator 5; VERILATOR=... voor een eigen plek)
H=$(cd "$(dirname "$0")" && pwd); V=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); mkdir -p "$2"
exec ${VERILATOR:-verilator} --cc --exe --build -j ${TAKEN:-8} -O3 --x-assign fast --x-initial fast --no-assert -Wno-fatal -Wno-lint -Wno-style --top-module VexiiRiscv --Mdir "$2" \
    -CFLAGS "-O3 -march=native" -o sim "$V" "$H/sim_kern.cpp"
