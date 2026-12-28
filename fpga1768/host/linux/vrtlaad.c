// vrtlaad - zet een .rbf in het SRAM van de FPGA op de 1768. Alleen gebruiken met akkoord van de gebruiker en met een draaiende ventilator.
// Gebruik: vrtlaad ontwerp.rbf [MHz]
#include "kabel.h"
#include "usb_linux.h"
#include <signal.h>
int main(int n, char **a) {
    if (n < 2) { fprintf(stderr, "gebruik: vrtlaad ontwerp.rbf [MHz]\n"); return 2; }
    FILE *f = fopen(a[1], "rb"); if (!f) { perror(a[1]); return 1; }
    fseek(f, 0, SEEK_END); long k = ftell(f); rewind(f);
    uint8_t *d = malloc(k > 0 ? k : 1); if (k < 1000000 || !d || fread(d, 1, k, f) != (size_t)k) stop("dit is geen volledig .rbf-bestand");
    fclose(f); signal(SIGHUP, SIG_IGN); signal(SIGPIPE, SIG_IGN); signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN);     // niet halverwege stoppen
    usb_open(); kabel_begin(n > 2 && atof(a[2]) > 0 ? atof(a[2]) : 10); laad(d, k, wacht_ms); usb_dicht(); return 0;
}
