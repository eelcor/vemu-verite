#!/bin/sh
# Simulatie met de z86 bouwen in Verilator: pc/bouw.sh <map z86> <uitvoermap> [bord | dos <volledig pad van z86_pc> [vrt | voodoo]]. GELUID=1 ervoor zet er bij `dos` een Sound Blaster in (zie geluid_herstel.py). In de map van z86 eerst `make microcode-rtl`.
# Zonder `bord`: de kleine pc met de Vérité (tb_pc). Met `bord`: het hele bordontwerp met een model van het DDR4, via JTAG (tb_1768pc).
# Met `dos`: het bordontwerp met de DOS-pc (tb_1768dos). Met `vrt` erachter hangt de Vérité daar als PCI-kaart aan.
# Met `voodoo` ook een Voodoo ernaast; ZSST=<map van zSST> is dan nodig (niet meegeleverd). VOODOO2=1 ervoor maakt er een Voodoo 2 van.
# Draaien in <uitvoermap>/run, met demo.hex erbij (python3 tools/pc_demo.py --rom demo.hex). DRADEN=6 rekent op zes kernen.
set -e
Z=$(cd "$1" && pwd); H=$(cd "$(dirname "$0")/.." && pwd); mkdir -p "$2/run/.build/microcode-rtl"; U=$(cd "$2" && pwd)
cd "$Z"; python3 "$H/pc/z86_herstel.py" "$Z" "$U/herstel"; sed "s#^.*execution/ieu.sv#$U/herstel/ieu.sv#; s#^.*memory/l1_dcache.sv#$U/herstel/l1_dcache.sv#" rtl/files.f > "$U/files.f"     # fout in z86, zie z86_herstel.py
cp .build/microcode-rtl/*.mem "$U/run/.build/microcode-rtl/"
if [ "$3" = dos ]; then P=$4/rtl/pc; F=$H/fpga1768; TOP=tb_1768dos
    [ "$5" = vrt ] && MET=-DVRTPCI || MET=
    if [ "$5" = voodoo ]; then D=$(cd "$ZSST" && pwd); MET="-DVRTPCI -DVOODOO $(sed -n '/^RTL :=/,/^$/p' "$D/Makefile" | grep -o '[a-z0-9_/]*\.sv' | sed "s#^#$D/#" | tr '\n' ' ') $H/pc/voodoo_lod.sv ${VOODOO2:+-DVOODOO2 $H/pc/voodoo2_tmus.sv $H/pc/voodoo2_voor.sv} $H/pc/voodoo_host.sv $H/pc/voodoo.sv"
        export VOODOO2; python3 "$H/pc/zsst_herstel.py" "$D" "$U/herstel"; MET=$(echo "$MET" | sed "$(ls "$U/herstel" | grep "^sst1" | sed "s,.*,s#[^ ]*/&#$U/herstel/&#;,")"); fi     # fout in zSST, zie zsst_herstel.py
    [ -z "$GELUID" ] || MET="$MET -DGELUID $(python3 "$H/pc/geluid_herstel.py" "$4" "$U/herstel" | sed "s#^#$U/herstel/#" | tr '\n' ' ') $H/pc/geluid.sv"
    EXTRA="$MET -DDDR4 -DDOS -DSYNTHESIS $F/jtag_brug.sv $F/jpeg_tab.sv $F/jpeg_enc.sv $F/ddr4_mem.sv $F/emif_model.sv $F/verite_1768.sv $F/tb_1768dos.sv"
    EXTRA="$EXTRA $P/iobus_adapter.sv $P/pic_inta_bridge.sv $P/soc/pic.v $P/soc/pit_counter.v $P/soc/pit.v $P/soc/rtc.v $P/common/simple_ram.v $H/pc/ide_schijf.sv $H/pc/toetsenbord.sv $H/pc/vga.sv $H/pc/pc_dos.sv"
elif [ "$3" = bord ]; then TOP=tb_1768pc; F=$H/fpga1768; EXTRA="-DDDR4 -DPC $F/jtag_brug.sv $F/jpeg_tab.sv $F/jpeg_enc.sv $F/ddr4_mem.sv $F/emif_model.sv $F/verite_1768.sv $F/tb_1768pc.sv"
else TOP=tb_pc; EXTRA=$H/pc/tb_pc.sv; fi
R=$H/rtl
${VERILATOR:-verilator} --binary --timing -j ${J:-8} -O3 --no-assert ${DRADEN:+--threads $DRADEN} -CFLAGS "-O3 -march=native" --x-initial 0 -Wno-fatal -Wno-lint -Wno-style \
    -Wno-USEBEFOREDECL --top-module $TOP --Mdir "$U" -o $TOP -DZ86_L2 -DZ86_HARDWARE -DZ86_PROFILE_LITE -f "$U/files.f" "$H/pc/pc_klein.sv" "$H/rtl/crtc.sv" "$H/pc/vrt_host.sv" \
    $R/vrt_delen.sv $R/risc_core.sv $R/geheugen.sv $R/fill_engine.sv $R/driehoek.sv $R/kleurpijp.sv $R/pixel_engine.sv $R/verite_chip.sv $EXTRA
