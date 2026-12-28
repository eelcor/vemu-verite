#!/bin/sh
# Bouwt vrtjtag en vrtlaad op een Linux-machine; alleen een C-compiler nodig.
cd "$(dirname "$0")" || exit 1
for p in vrtjtag vrtlaad; do ${CC:-cc} -std=gnu99 -O2 -Wall -Wextra -Wno-unused-function -o $p $p.c || exit 1; done
