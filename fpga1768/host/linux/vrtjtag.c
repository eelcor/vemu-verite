// vrtjtag voor Linux - zelfde opdrachten als de Mac-versie. Laadt nooit een ontwerp op de kaart; dat doet vrtlaad.
// Gebruik: vrtjtag [MHz]   of   vrtjtag keten (leest alleen het nummer van de FPGA)
#include "kabel.h"
#include "usb_linux.h"
#include <poll.h>
#include <signal.h>
static int invoer(void) { struct pollfd p = {0, POLLIN, 0}; return poll(&p, 1, 0) > 0; }
int main(int n, char **a) {
    signal(SIGHUP, SIG_IGN); signal(SIGPIPE, SIG_IGN);      // valt ssh weg, dan eindigt stdin en sluiten we netjes af
    double mhz = n > 1 ? atof(a[1]) : 10; int keten = n > 1 && !strcmp(a[1], "keten");
    usb_open(); kabel_begin(mhz > 0 ? mhz : 10); if (!keten) { brug_begin(); er_is_invoer = invoer; setvbuf(stdin, NULL, _IONBF, 0); bedien(stdin, stdout); }
    usb_dicht(); return 0;
}
