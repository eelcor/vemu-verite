/* Kleine C-bibliotheek voor een kale RISC-V: net genoeg voor Quake. Bestanden staan in het geheugen (zie bestanden[] in bord.c); schrijven gaat nergens heen. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdint.h>
#include "../bord.h"
int errno;
static FILE open_[16], uit_; FILE *stdout = &uit_, *stderr = &uit_, *stdin = &uit_;

void *memcpy(void *d, const void *s, size_t n) {
    unsigned char *a = d; const unsigned char *b = s;
    if (!(((uintptr_t)a | (uintptr_t)b) & 3)) {
        uint32_t *x = (uint32_t *)a; const uint32_t *y = (const uint32_t *)b;
        for (; n >= 16; n -= 16, x += 4, y += 4) { uint32_t p = y[0], q = y[1], r = y[2], t = y[3]; x[0] = p; x[1] = q; x[2] = r; x[3] = t; }
        for (; n >= 4; n -= 4) *x++ = *y++;
        a = (unsigned char *)x; b = (const unsigned char *)y;
    }
    while (n--) *a++ = *b++;
    return d;
}
void *memmove(void *d, const void *s, size_t n) {
    unsigned char *a = d; const unsigned char *b = s;
    if (a <= b || a >= b + n) return memcpy(d, s, n);          /* memcpy loopt vooruit en leest hooguit vier woorden voor */
    while (n--) a[n] = b[n];
    return d;
}
void *memset(void *d, int c, size_t n) {
    unsigned char *a = d; uint32_t w = (unsigned char)c * 0x01010101u;
    while (n && ((uintptr_t)a & 3)) { *a++ = c; n--; }
    uint32_t *x = (uint32_t *)a;
    for (; n >= 16; n -= 16, x += 4) x[0] = x[1] = x[2] = x[3] = w;
    for (; n >= 4; n -= 4) *x++ = w;
    a = (unsigned char *)x; while (n--) *a++ = c;
    return d;
}
int memcmp(const void *a, const void *b, size_t n) { const unsigned char *p = a, *q = b; for (; n; n--, p++, q++) if (*p != *q) return *p - *q; return 0; }
size_t strlen(const char *s) { const char *p = s; while (*p) p++; return p - s; }
char *strcpy(char *d, const char *s) { char *r = d; while ((*d++ = *s++)); return r; }
char *strncpy(char *d, const char *s, size_t n) { size_t i = 0; for (; i < n && s[i]; i++) d[i] = s[i]; for (; i < n; i++) d[i] = 0; return d; }
char *strcat(char *d, const char *s) { strcpy(d + strlen(d), s); return d; }
int strncmp(const char *a, const char *b, size_t n) { for (; n; n--, a++, b++) { if (*a != *b) return (unsigned char)*a - (unsigned char)*b; if (!*a) break; } return 0; }
int strcmp(const char *a, const char *b) { return strncmp(a, b, (size_t)-1); }
static int kl(int c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }
int strncasecmp(const char *a, const char *b, size_t n) { for (; n; n--, a++, b++) { int d = kl((unsigned char)*a) - kl((unsigned char)*b); if (d) return d; if (!*a) break; } return 0; }
int strcasecmp(const char *a, const char *b) { return strncasecmp(a, b, (size_t)-1); }
char *strchr(const char *s, int c) { for (;; s++) { if (*s == (char)c) return (char *)s; if (!*s) return 0; } }
char *strrchr(const char *s, int c) { const char *r = 0; for (;; s++) { if (*s == (char)c) r = s; if (!*s) return (char *)r; } }
char *strstr(const char *s, const char *z) { size_t n = strlen(z); for (; *s || !n; s++) { if (!strncmp(s, z, n)) return (char *)s; if (!*s) break; } return 0; }

int abs(int x) { return x < 0 ? -x : x; }
static uint32_t zaad = 1; void srand(unsigned z) { zaad = z; }
int rand(void) { zaad = zaad * 214013u + 2531011u; return zaad >> 16 & 0x7fff; }
double atof(const char *s) {
    double r = 0, m = 1; int neg = 0; while (*s == ' ' || *s == '\t' || *s == '\n') s++;
    if (*s == '-') { neg = 1; s++; } else if (*s == '+') s++;
    for (; *s >= '0' && *s <= '9'; s++) r = r * 10 + (*s - '0');
    if (*s == '.') for (s++; *s >= '0' && *s <= '9'; s++) { m *= 10; r = r * 10 + (*s - '0'); }
    r /= m; if (*s == 'e' || *s == 'E') { int e = atoi(s + 1); for (; e > 0; e--) r *= 10; for (; e < 0; e++) r /= 10; }
    return neg ? -r : r;
}
int atoi(const char *s) { int r = 0, neg = 0; while (*s == ' ' || *s == '\t' || *s == '\n') s++; if (*s == '-') { neg = 1; s++; } else if (*s == '+') s++; for (; *s >= '0' && *s <= '9'; s++) r = r * 10 + (*s - '0'); return neg ? -r : r; }
extern char _vrij[]; static char *top = _vrij;                  /* Quake vraagt zijn geheugen een keer en houdt het */
/* elk blok heeft 16 bytes ervoor met zijn maat; vrije blokken blijven heel en worden hergebruikt als ze hooguit twee keer te groot zijn */
typedef struct blok { size_t maat; struct blok *volgend; uint32_t x[2]; } blok_t; static blok_t *leeg;
void *malloc(size_t n) {
    n = (n + 15) & ~15u; for (blok_t **q = &leeg; *q; q = &(*q)->volgend) if ((*q)->maat >= n && (*q)->maat <= 2 * n) { blok_t *b = *q; *q = b->volgend; return b + 1; }
    blok_t *b = (blok_t *)(((uintptr_t)top + 15) & ~15u); if (n > RAM_EIND || (uintptr_t)(b + 1) + n > RAM_EIND) return 0; b->maat = n; top = (char *)(b + 1) + n; return b + 1;
}
void free(void *p) { if (p) { blok_t *b = (blok_t *)p - 1; b->volgend = leeg; leeg = b; } }
void *calloc(size_t a, size_t b) { void *p = malloc(a * b); if (p) memset(p, 0, a * b); return p; }
void *realloc(void *p, size_t n) { void *q = malloc(n); if (p && q) { size_t m = ((blok_t *)p - 1)->maat; memcpy(q, p, m < n ? m : n); free(p); } return q; }
char *getenv(const char *n) { (void)n; return 0; }
void abort(void) { printf("abort\n"); exit(134); }

/* rekenen: afwijking onder 1e-9 in het gebied dat Quake gebruikt */
double sqrt(double x) { __asm__("fsqrt.d %0, %1" : "=f"(x) : "f"(x)); return x; }
double fabs(double x) { return __builtin_fabs(x); }
double floor(double x) { if (fabs(x) >= 2147483648.0) return x; int i; __asm__("fcvt.w.d %0, %1, rdn" : "=r"(i) : "f"(x)); return i; }
double ceil(double x) { return -floor(-x); }
double fmod(double x, double y) { double q = x / y; q = q < 0 ? ceil(q) : floor(q); return x - q * y; }
static double kwart(double x, int k) {
    double q = floor(x * (2 / M_PI) + 0.5), z; k += (int)q & 3; x = (x - q * 1.57079632673412561417) - q * 6.07710050650619224932e-11; z = x * x;
    double r = k & 1 ? 1 + z * (-.5 + z * (1. / 24 + z * (-1. / 720 + z * (1. / 40320 + z * (-1. / 3628800 + z / 479001600)))))
                     : x * (1 + z * (-1. / 6 + z * (1. / 120 + z * (-1. / 5040 + z * (1. / 362880 + z * (-1. / 39916800 + z / 6227020800.))))));
    return k & 2 ? -r : r;
}
double sin(double x) { return kwart(x, 0); }
double cos(double x) { return kwart(x, 1); }
double tan(double x) { return sin(x) / cos(x); }
double atan(double x) {
    double t = fabs(x), b = 0, z, r; if (t > 1) { t = 1 / t; b = M_PI / 2; }
    double o = 0; if (t > 0.26794919243112270647) { t = (t * 1.7320508075688772 - 1) / (t + 1.7320508075688772); o = M_PI / 6; }
    z = t * t; r = o + t * (1 + z * (-1. / 3 + z * (.2 + z * (-1. / 7 + z * (1. / 9 + z * (-1. / 11 + z * (1. / 13 - z / 15)))))));
    if (b != 0) r = b - r;
    return x < 0 ? -r : r;
}
double atan2(double y, double x) { if (x == 0) return y == 0 ? 0 : y > 0 ? M_PI / 2 : -M_PI / 2; double r = atan(y / x); return x > 0 ? r : y >= 0 ? r + M_PI : r - M_PI; }
double exp(double x) {
    if (x > 709) return 1e308; if (x < -700) return 0;
    double k = floor(x * 1.44269504088896340736 + .5), r = x - k * 0.69314718055994530942, s = 1, t = 1; for (int i = 1; i < 13; i++) { t *= r / i; s += t; }
    union { double d; uint64_t u; } e; e.u = (uint64_t)((int)k + 1023) << 52; return s * e.d;
}
double log(double x) {
    if (x <= 0) return -1e308; union { double d; uint64_t u; } v = { x }; int e = (int)(v.u >> 52) - 1023; v.u = (v.u & 0xfffffffffffffull) | 0x3ff0000000000000ull; if (v.d > 1.4142135623730951) { v.d /= 2; e++; }
    double t = (v.d - 1) / (v.d + 1), z = t * t, s = 0; for (int i = 17; i > 0; i -= 2) s = s * z + 1.0 / i;
    return 2 * t * s + e * 0.69314718055994530942;
}
double pow(double x, double y) { if (y == 0) return 1; if (x == 0) return 0; int i = (int)y; if (x < 0) { double r = exp(y * log(-x)); return i & 1 ? -r : r; } return exp(y * log(x)); }

/* 64-bits delen: rv32 heeft daar geen opdracht voor */
uint64_t __udivmoddi4(uint64_t a, uint64_t b, uint64_t *rest) { uint64_t q = 0, r = 0; for (int i = 63; i >= 0; i--) { r = r << 1 | (a >> i & 1); if (r >= b) { r -= b; q |= 1ull << i; } } if (rest) *rest = r; return q; }
uint64_t __udivdi3(uint64_t a, uint64_t b) { return __udivmoddi4(a, b, 0); }
uint64_t __umoddi3(uint64_t a, uint64_t b) { uint64_t r; __udivmoddi4(a, b, &r); return r; }
int64_t __divdi3(int64_t a, int64_t b) { uint64_t q = __udivdi3(a < 0 ? -a : a, b < 0 ? -b : b); return (a < 0) != (b < 0) ? -q : q; }
double __floatundidf(uint64_t a) { return (double)(uint32_t)(a >> 32) * 4294967296.0 + (double)(uint32_t)a; }
double __floatdidf(int64_t a) { return a < 0 ? -__floatundidf(-(uint64_t)a) : __floatundidf(a); }
uint64_t __fixunsdfdi(double a) { uint32_t h = a / 4294967296.0; return (uint64_t)h << 32 | (uint32_t)(a - h * 4294967296.0); }

/* tekst */
int vsnprintf(char *b, size_t max, const char *f, va_list a) {
    size_t n = 0;
#define ZET(c) do { char c_ = (c); if (n + 1 < max) b[n] = c_; n++; } while (0)
    for (; *f; f++) {
        if (*f != '%') { ZET(*f); continue; }
        int links = 0, nul = 0, plus = 0, breed = 0, prec = -1; char t[340]; const char *s = t; int l = 0, neg = 0;
        for (f++; ; f++) { if (*f == '-') links = 1; else if (*f == '0') nul = 1; else if (*f == '+') plus = 1; else if (*f != ' ' && *f != '#') break; }
        if (*f == '*') { breed = va_arg(a, int); f++; } else for (; *f >= '0' && *f <= '9'; f++) breed = breed * 10 + *f - '0';
        if (*f == '.') { prec = 0; f++; if (*f == '*') { prec = va_arg(a, int); f++; } else for (; *f >= '0' && *f <= '9'; f++) prec = prec * 10 + *f - '0'; }
        while (*f == 'l' || *f == 'h') f++;
        if (*f == 's') { s = va_arg(a, const char *); if (!s) s = "(null)"; while (s[l] && (prec < 0 || l < prec)) l++; nul = 0; }
        else if (*f == 'c') { t[0] = va_arg(a, int); l = 1; nul = 0; }
        else if (*f == 'i' || *f == 'd' || *f == 'u' || *f == 'x' || *f == 'X' || *f == 'p' || *f == 'o') {
            unsigned v = va_arg(a, unsigned), g = *f == 'x' || *f == 'X' || *f == 'p' ? 16 : *f == 'o' ? 8 : 10; char u[16]; int k = 0;
            if ((*f == 'i' || *f == 'd') && (int)v < 0) { neg = 1; v = -v; }
            do { u[k++] = (*f == 'X' ? "0123456789ABCDEF" : "0123456789abcdef")[v % g]; v /= g; } while (v);
            while (k < prec && k < 15) u[k++] = '0';
            while (k) t[l++] = u[--k];
        } else if (*f == 'f' || *f == 'g' || *f == 'e') {
            double v = va_arg(a, double); int p = prec < 0 ? 6 : prec > 9 ? 9 : prec; if (v < 0) { neg = 1; v = -v; }
            if (v != v || v > 1e18) { t[0] = '?'; l = 1; }
            else { uint32_t m = 1; for (int i = 0; i < p; i++) m *= 10; uint64_t h = (uint64_t)v; uint32_t r = (uint32_t)((v - (double)h) * m + .5); if (r >= m) { r -= m; h++; }
                char u[24]; int k = 0; do { u[k++] = '0' + (int)(h % 10); h /= 10; } while (h); while (k) t[l++] = u[--k];
                if (p) { t[l++] = '.'; for (uint32_t d = m / 10; d; d /= 10) t[l++] = '0' + r / d % 10; }
                if (*f == 'g' && p) { while (t[l - 1] == '0') l--; if (t[l - 1] == '.') l--; } }
        } else { t[0] = *f; l = 1; if (!*f) break; }
        int w = breed - l - (neg || plus);
        if (!links && !nul) for (; w > 0; w--) ZET(' ');
        if (neg) ZET('-'); else if (plus) ZET('+');
        if (!links && nul) for (; w > 0; w--) ZET('0');
        for (int i = 0; i < l; i++) ZET(s[i]);
        for (; w > 0; w--) ZET(' ');
    }
    if (max) b[n < max ? n : max - 1] = 0;
    return n;
}
int snprintf(char *b, size_t m, const char *f, ...) { va_list a; va_start(a, f); int n = vsnprintf(b, m, f, a); va_end(a); return n; }
int vsprintf(char *b, const char *f, va_list a) { return vsnprintf(b, 1 << 20, f, a); }
int sprintf(char *b, const char *f, ...) { va_list a; va_start(a, f); int n = vsprintf(b, f, a); va_end(a); return n; }
int vprintf(const char *f, va_list a) { static char b[4096]; int n = vsnprintf(b, sizeof b, f, a); bord_tekst(b); return n; }
int printf(const char *f, ...) { va_list a; va_start(a, f); int n = vprintf(f, a); va_end(a); return n; }
int puts(const char *s) { return printf("%s\n", s); }
int putchar(int c) { return printf("%c", c); }
int fprintf(FILE *u, const char *f, ...) { if (u != &uit_) return 0; va_list a; va_start(a, f); int n = vprintf(f, a); va_end(a); return n; }

/* bestanden: alleen lezen, uit het geheugen */
FILE *fopen(const char *naam, const char *hoe) {
    if (hoe[0] == 'a') return &uit_;                           /* iets ergens achter zetten: gewoon op het scherm */
    const void *p; int n = hoe[0] == 'r' ? bord_bestand(naam, &p) : -1; if (n < 0) return 0;
    for (int i = 0; i < 16; i++) if (!open_[i].bezet) { open_[i] = (FILE){ p, n, 0, 1 }; return &open_[i]; }
    return 0;
}
int fclose(FILE *f) { f->bezet = 0; return 0; }
int fseek(FILE *f, long n, int hoe) { f->plek = n + (hoe == SEEK_CUR ? f->plek : hoe == SEEK_END ? f->lang : 0); return 0; }
long ftell(FILE *f) { return f->plek; }
size_t fread(void *d, size_t g, size_t n, FILE *f) { size_t w = g * n, over = f->lang > f->plek ? f->lang - f->plek : 0; if (w > over) w = over; memcpy(d, f->p + f->plek, w); f->plek += w; return g ? w / g : 0; }
size_t fwrite(const void *d, size_t g, size_t n, FILE *f) { (void)d; (void)g; (void)f; return n; }
int fgetc(FILE *f) { return f->plek < f->lang ? f->p[f->plek++] : EOF; }
int feof(FILE *f) { return f->plek >= f->lang; }
int fflush(FILE *f) { (void)f; return 0; }
int fscanf(FILE *f, const char *o, ...) { (void)f; (void)o; return 0; }        /* alleen voor bewaarde spellen, en die zijn er niet */
double asin(double x) { return atan2(x, sqrt(1 - x * x)); }
