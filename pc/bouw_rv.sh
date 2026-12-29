#!/bin/sh
# Het bordontwerp met de RISC-V (tb_1768rv) bouwen in Verilator 5: pc/bouw_rv.sh VexiiRiscv.v uitvoermap. De kern is van derden (MIT) en gaat niet mee; zie docs/RISCV.md.
# KLOK=120 ervoor geeft de RISC-V een eigen klok, zoals op de kaart, in plaats van 50 MHz.
# ZSST=<map> ervoor zet er een Voodoo 2 naast (zSST, ook niet meegeleverd); VDKLOK=60000000 geeft die een eigen klok in Hz in plaats van 50 MHz (alleen met KLOK).
set -e
V=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); H=$(cd "$(dirname "$0")/.." && pwd); mkdir -p "$2"; U=$(cd "$2" && pwd); F=$H/fpga1768; R=$H/rtl
sed 's#/\*verilator public\*/##g' "$V" > "$U/kern.v"; V=$U/kern.v      # die merken houden het versnellen tegen
[ -z "$KLOK" ] || EXTRA="-DPCKLOK=${KLOK}000000 -DTB_MHZ=$KLOK $H/pc/klokkies.sv"
if [ -n "$ZSST" ]; then D=$(cd "$ZSST" && pwd); VOODOO2=1; export VOODOO2; python3 "$H/pc/zsst_herstel.py" "$D" "$U/herstel"
    MET="-DVOODOO -DVOODOO2 ${VDKLOK:+-DVDKLOK=$VDKLOK} $(sed -n '/^RTL :=/,/^$/p' "$D/Makefile" | grep -o '[a-z0-9_/]*\.sv' | sed "s#^#$D/#" | tr '\n' ' ') $H/pc/voodoo_lod.sv $H/pc/voodoo2_tmus.sv $H/pc/voodoo2_voor.sv"
    MET=$(echo "$MET" | sed "$(ls "$U/herstel" | grep "^sst1" | sed "s,.*,s#[^ ]*/&#$U/herstel/&#;,")"); NA=$H/pc/voodoo.sv; fi
${VERILATOR:-verilator} --binary --timing -j ${J:-8} -O3 --no-assert ${DRADEN:+--threads $DRADEN} -CFLAGS "-O3 -march=native" --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-USEBEFOREDECL --top-module tb_1768rv --Mdir "$U" -o tb_1768rv \
    $EXTRA $MET -DDDR4 -DDOS -DVRTPCI -DRISCV -DSYNTHESIS "$V" $H/pc/voodoo_host.sv $NA $H/pc/rv_brug.sv $H/pc/pc_rv.sv $H/pc/vrt_host.sv $R/crtc.sv $R/vrt_delen.sv $R/risc_core.sv $R/geheugen.sv $R/fill_engine.sv $R/driehoek.sv $R/kleurpijp.sv $R/pixel_engine.sv $R/verite_chip.sv \
    $F/jtag_brug.sv $F/jpeg_tab.sv $F/jpeg_enc.sv $F/ddr4_mem.sv $F/emif_model.sv $F/verite_1768.sv $F/tb_1768rv.sv
