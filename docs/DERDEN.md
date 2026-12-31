# Van anderen: bronnen, licenties en wat niet is meegeleverd

Deze map bevat alleen eigen werk, plus korte aanhalingen die nodig zijn om de bron van een ander automatisch aan te passen. Alles hieronder haal je zelf op.

## Hardware-bronnen

| Project | Licentie | Waarvoor | Wat wij ermee doen |
|---|---|---|---|
| [z86](https://github.com/nand2mario/z86) | Apache 2.0 | de x86-processor | `pc/z86_herstel.py` herstelt in een kopie een fout met geannuleerde delingen |
| [z86_pc](https://github.com/nand2mario/z86_pc) | Apache 2.0; de OPL3 daarin is LGPL en andere delen hebben een eigen licentie | interrupts, tijdklok, CMOS, I/O-brug, DMA, SB16 en OPL3 | `pc/geluid_herstel.py` maakt aangepaste kopieën |
| [zSST](https://github.com/nand2mario/zSST) | Apache 2.0 | de Voodoo 1 | `pc/zsst_herstel.py` herstelt vijf fouten in een kopie; met `voodoo2` zet het er ook twee textuureenheden in |
| [VexiiRiscv](https://github.com/SpinalHDL/VexiiRiscv) | MIT | een RISC-V-kern voor de Arria 10 (alleen proefsynthese en simulatie) | `fpga1768/proef_riscv.py` en `riscv/sim_kern.sh` zetten er een proef omheen |

De herstelscripts noemen steeds een paar regels uit het origineel om de plek te vinden, en stoppen als de bron er anders uitziet. De herstelde bestanden staan niet in deze map.

## Programma's en BIOS'en

| Wat | Waar het hoort |
|---|---|
| Bochs-BIOS (`boot0.rom`) en de vrije video-BIOS (`VGABIOS-lgpl-latest.bin`) | `pc/dos/` |
| [FreeDOS](https://www.freedos.org) als schijfbeeld | `pc/dos/` |
| Quake, vQuake en QDOS, uit eigen exemplaren | op het schijfbeeld, met `tools/dos.py zet` |
| Microcode uit de driver van Rendition (`V20002D.UC`, `V2000GL.UC`) | `drv/`, nodig voor `uc2d_demo.py` en `ucgl_demo.py`, en `V2000GL.UC` voor GLQuake (RISC-V en DOS) |
| [Quake](https://github.com/id-Software/Quake) als bron (id Software, GPL-2.0-or-later) en een eigen `pak0.pak`, voor de RISC-V- en de DOS-versie | `riscv/bron/quake` en `riscv/uit/` |
| Het taalmodel `tinystories-15m.trit` en `logits.bin` uit [trit](https://github.com/AutumnTrace/trit) (gewichten: CDLA-Sharing-1.0) | `bitnet/model/` |
| Het beslismodel [`needle3.cact`](https://huggingface.co/Cactus-Compute/needle3) van Cactus Compute (Apache 2.0) | `needle/model/` |
| Nederlandse zinnen van [Tatoeba](https://tatoeba.org) en hun schrijvers (CC BY 2.0 FR), om het Nederlandse beslismodel mee te trainen | `needle/nl/data/` |
| QEMU 11.0.0 als bron, voor de Vérité en de Voodoo als PCI-kaart in QEMU | `pc/dos/qemu/` |

Geen van deze bestanden zit in git; `.gitignore` houdt de mappen buiten. `tools/vquake_groot.py`, `tools/vquake_snel.py` en `tools/uc_patch.py` passen alleen je eigen lokale kopie aan. Verspreid het resultaat niet.

Ook de FPGA-bestanden (`.rbf`) zitten er niet bij: daar zit werk van anderen in, waaronder de DDR4-regelaar van Intel.

## Documentatie

- *V2200 technical specifications* van Rendition, te vinden op vgamuseum.info. De feiten die eruit komen, staan met `[S]` in `SPEC_NOTES.md`.
- De Catapult 1768: [tow3rs/catapult-v3-smartnic-re](https://github.com/tow3rs/catapult-v3-smartnic-re),
  [KiritakeKumi/MS1768-Arria10-BasePackage](https://github.com/KiritakeKumi/MS1768-Arria10-BasePackage) (pennen en DDR4-toets, MIT) en
  [chdxD1/catapult-v3-smartnic-fpga](https://github.com/chdxD1/catapult-v3-smartnic-fpga).

## Licenties in deze map

`pc/qemu/verite_pci.c` en `pc/qemu/voodoo_pci.c` zijn GPL-2.0-or-later, omdat ze deel worden van QEMU. Dat geldt ook voor `riscv/profiel.c`. In `riscv/` zijn `sys_rv.c`, `vid_rv.c` en `vid_gl_rv.c`, en `pc/quake/vid_vrt.c`, GPL-2.0-or-later, omdat ze bij de bron van Quake horen. De rest van de eigen code en teksten valt onder
[Apache 2.0](../LICENSE). Apache 2.0 en GPL versie 2 gaan niet samen in één verspreid programma: bouw de QEMU met de Vérité-kaart dus voor eigen gebruik en geef dat programma niet door.

De spelbeelden in `docs/schermen/` tonen werk van id Software en vallen niet onder deze licentie.
