#!/bin/sh
# Voor kaart1768.py --vrtjtag: start vrtjtag op de machine waar de kaart aan hangt. KAART_HOST en KAART_PAD wijzen de plek aan;
# ze mogen ook in op_afstand.lokaal staan, naast dit script (gaat niet mee in git).
L="$(dirname "$0")/op_afstand.lokaal"; [ -f "$L" ] && . "$L"
exec ssh -T -o BatchMode=yes -o ClearAllForwardings=yes "${KAART_HOST:?zet KAART_HOST, bijvoorbeeld mijnmachine.local}" "${KAART_PAD:?zet KAART_PAD, de map met vrtjtag}/vrtjtag" "$@"
