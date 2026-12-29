#!/bin/bash
# bouw_dos.sh Z86 Z86_PC UIT [verilator-opties]: de DOS-pc (pc_dos.sv) met testbank in Verilator 5; maakt UIT/draai, dat alle +opties van tb_dos.sv kent.
# -GVRT=1 zet de Vérité erbij als PCI-kaart; geef dan ook +rom= (tools/vrtbios.py).
# -GGELUID=1 zet er een Sound Blaster 16 in (DMA, SB16 en OPL3 uit z86_pc, zie geluid_herstel.py).
# ZSST=<map> met -GVDX=1 zet er een Voodoo naast (zSST, ook van nand2mario en niet meegeleverd).
# VOODOO2=1 erbij maakt daar een Voodoo 2 van.
# Z86 en Z86_PC zijn de mappen van https://github.com/nand2mario (niet meegeleverd). -GSNEL=1 geeft geheugen en pc dezelfde klok: ruim drie keer zo snel.
# PROFIEL=vol neemt de volledige z86 in plaats van de kleine.
set -e
V=; [ -z "$ZSST" ] || V="$(cd "$ZSST" && sed -n '/^RTL :=/,/^$/p' Makefile | grep -o '[a-z0-9_/]*\.sv' | sed "s#^#$PWD/#") $(cd "$(dirname "$0")" && pwd)/voodoo_lod.sv $(cd "$(dirname "$0")" && pwd)/voodoo_host.sv $(cd "$(dirname "$0")" && pwd)/voodoo.sv"
[ -z "$VOODOO2" ] || V="-DVOODOO2 $(echo "$V" | sed 's#[^ ]*/voodoo_host.sv#&#; s#\([^ ]*\)/voodoo_host.sv#\1/voodoo2_tmus.sv \1/voodoo2_voor.sv &#')"; export VOODOO2
B=$(cd "$(dirname "$0")" && pwd); Z=$(cd "$1" && pwd); P=$(cd "$2" && pwd)/rtl/pc; mkdir -p "$3"; U=$(cd "$3" && pwd); shift 3
[ -e "$Z/.build/microcode-rtl/microcode_pkg.sv" ] || make -C "$Z" microcode-rtl
F=$(sed 's/#.*//; s/^[[:space:]]*//' "$Z/rtl/files.f" | grep -v '^$' | sed "s#^\([^+-]\)#$Z/\1#; s#+incdir+#+incdir+$Z/#")
python3 "$B/z86_herstel.py" "$Z" "$U/herstel"; F=$(echo "$F" | sed "s#^.*/execution/ieu.sv#$U/herstel/ieu.sv#; s#^.*/memory/l1_dcache.sv#$U/herstel/l1_dcache.sv#")          # fout in z86, zie z86_herstel.py
[ -z "$ZSST" ] || { python3 "$B/zsst_herstel.py" "$ZSST" "$U/herstel"; V=$(echo "$V" | sed "$(ls "$U/herstel" | grep "^sst1" | sed "s,.*,s#[^ ]*/&#$U/herstel/&#;,")"); }     # en in zSST, zie zsst_herstel.py
case " $* " in *" -GGELUID=1 "*) V="$(python3 "$B/geluid_herstel.py" "$P/../.." "$U/herstel" | sed "s#^#$U/herstel/#") $B/geluid.sv $V";; esac
${VERILATOR:-verilator} --binary --timing -O3 -j "${TAKEN:-8}" --threads "${DRADEN:-4}" --Mdir "$U/obj" --no-assert -DSYNTHESIS --x-initial fast --x-assign fast \
  --output-split 15000 --output-split-cfuncs 500 -Wno-fatal -Wno-lint -Wno-style -Wno-USEBEFOREDECL -Wno-MULTIDRIVEN -DZ86_L2 -DZ86_HARDWARE $([ "$PROFIEL" = vol ] || echo -DZ86_PROFILE_LITE) \
  --top-module tb_dos -CFLAGS "-O3 -march=native" "$@" -o sim $F $V "$P"/{iobus_adapter,pic_inta_bridge}.sv "$P"/soc/{pic,pit_counter,pit,rtc}.v \
  "$P"/common/{simple_ram,simple_fifo,dpram}.v "$B"/../rtl/{vrt_delen,risc_core,geheugen,fill_engine,driehoek,kleurpijp,pixel_engine,verite_chip,crtc}.sv "$B"/{vrt_host,ide_schijf,toetsenbord,vga,pc_dos,tb_dos}.sv > "$U/bouw.txt" 2>&1 || { grep %Error "$U/bouw.txt" | head; exit 1; }
printf '#!/bin/bash\n# de microcode wordt gezocht vanaf de map van z86; geef bestanden daarom met hun volledige pad\ncd "%s" && exec "%s/obj/sim" "$@"\n' "$Z" "$U" > "$U/draai"; chmod +x "$U/draai"; echo "klaar: $U/draai"
