// usb_linux.h - de FT232H via usbfs, zonder libusb of libftdi. Vereist schrijfrecht op /dev/bus/usb/... (udev-regel, zie fpga1768/README.md).
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/usbdevice_fs.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static int usb_fd = -1;
static uint8_t in_b[8192]; static size_t in_n, in_p;

static void wacht_ms(int ms) { struct timespec t = {ms / 1000, ms % 1000 * 1000000L}; nanosleep(&t, NULL); }
static int getal(const char *map, const char *naam, int basis) {
    char p[400], b[32] = ""; snprintf(p, sizeof p, "/sys/bus/usb/devices/%s/%s", map, naam);
    FILE *f = fopen(p, "r"); if (!f) return -1;
    if (!fgets(b, sizeof b, f)) b[0] = 0;
    fclose(f); return b[0] ? (int)strtol(b, NULL, basis) : -1;
}
static int stuur(int verzoek, int waarde) {
    struct usbdevfs_ctrltransfer c = {0x40, verzoek, waarde, 1, 0, 2000, NULL}; return ioctl(usb_fd, USBDEVFS_CONTROL, &c);
}
static int pakket(int ms) {                                 // één leesactie; van elk pakket van 512 bytes zijn de eerste twee status
    uint8_t r[4096]; struct usbdevfs_bulktransfer b = {0x81, sizeof r, ms, r}; int n = ioctl(usb_fd, USBDEVFS_BULK, &b);
    if (n < 0) { if (errno == ETIMEDOUT) return 0; stop("lezen van de FT232H mislukt"); }
    in_n = in_p = 0;
    for (int i = 0; i < n; i += 512) { int k = n - i > 512 ? 512 : n - i; if (k > 2) { memcpy(in_b + in_n, r + i + 2, k - 2); in_n += k - 2; } }
    return (int)in_n;
}
void usb_uit(const uint8_t *d, size_t n) {
    while (n) {
        struct usbdevfs_bulktransfer b = {0x02, n > 16384 ? 16384 : n, 5000, (void *)d}; int k = ioctl(usb_fd, USBDEVFS_BULK, &b);
        if (k <= 0) stop("schrijven naar de FT232H mislukt");
        d += k; n -= k;
    }
}
void usb_in(uint8_t *d, size_t n) {
    struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
    while (n) {
        if (in_p == in_n && !pakket(1000)) { clock_gettime(CLOCK_MONOTONIC, &b); if (b.tv_sec - a.tv_sec > 3) stop("de FT232H antwoordt niet"); continue; }
        size_t k = in_n - in_p < n ? in_n - in_p : n; memcpy(d, in_b + in_p, k); in_p += k; d += k; n -= k;
    }
}
void usb_dicht(void) {
    if (usb_fd < 0) return;
    uint8_t los[3] = {0x80, 0, 0}; struct usbdevfs_bulktransfer b = {0x02, 3, 500, los};
    ioctl(usb_fd, USBDEVFS_BULK, &b); stuur(0x0B, 0);       // pennen los en MPSSE uit; ftdi_sio blijft los, zodat niets als seriële poort op TCK schrijft
    int i = 0; ioctl(usb_fd, USBDEVFS_RELEASEINTERFACE, &i); close(usb_fd); usb_fd = -1;
}
static void usb_open(void) {
    char p[64] = ""; DIR *m = opendir("/sys/bus/usb/devices"); int aantal = 0;
    for (struct dirent *e; m && (e = readdir(m));) if (getal(e->d_name, "idVendor", 16) == 0x0403 && getal(e->d_name, "idProduct", 16) == 0x6014) {
        snprintf(p, sizeof p, "/dev/bus/usb/%03d/%03d", getal(e->d_name, "busnum", 10), getal(e->d_name, "devnum", 10)); aantal++;
    }
    if (m) closedir(m);
    if (aantal != 1) stop(aantal ? "meer dan één FT232H gevonden" : "geen FT232H gevonden");
    if ((usb_fd = open(p, O_RDWR)) < 0) { perror(p); stop("de FT232H gaat niet open"); }
    struct usbdevfs_disconnect_claim c = {0, USBDEVFS_DISCONNECT_CLAIM_EXCEPT_DRIVER, "usbfs"};
    if (ioctl(usb_fd, USBDEVFS_DISCONNECT_CLAIM, &c)) { close(usb_fd); usb_fd = -1; stop("de FT232H is in gebruik door een ander programma"); }
    if (stuur(0, 0) < 0 || stuur(0, 1) < 0 || stuur(0, 2) < 0 || stuur(9, 2) < 0 || stuur(0x0B, 0) < 0 || stuur(0x0B, 0x0200) < 0) stop("de FT232H weigert de instellingen");
    wacht_ms(50); for (int i = 0; i < 8 && pakket(50); i++) {}
    in_n = in_p = 0;
}
