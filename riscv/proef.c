/* Proef voor de C-bibliotheek en de tekenlaag, zonder Quake: tests/riscv_test.py rekent de uitkomsten na. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <setjmp.h>
#include <GL/gl.h>
#include "bord.h"
#include "gl_verite.h"
static void getal(const char *n, double x, double r) { union { double d; uint32_t u[2]; } v = { r }; printf("R %s %.6f %08x%08x\n", n, x, v.u[1], v.u[0]); }
static void beeld(const char *n) { gv_beeld_klaar(); bord_bewaar(n, (void *)VRT_FIFO, 4 * gv_woorden()); }
int main(void) {
    static uint8_t a[64], b[64]; static unsigned t[32 * 32]; static jmp_buf j; int i;
    for (i = -40; i <= 40; i++) { double x = i * .37; getal("sin", x, sin(x)); getal("cos", x, cos(x)); getal("atan", x, atan(x)); getal("floor", x, floor(x)); getal("ceil", x, ceil(x)); getal("exp", x, exp(x)); if (i > 0) { getal("sqrt", x, sqrt(x)); getal("log", x, log(x)); } }
    for (i = 0; i < 24; i++) { double h = i * .2617993877991494; getal("atan2", h, atan2(sin(h), cos(h))); }
    getal("pow", 2.5, pow(2.5, 3.5)); getal("atof", 0, atof("-12.375")); getal("fmod", 7.5, fmod(7.5, 2));
    printf("T [%5d|%-5d|%05d|%x|%s|%.3s|%c|%3i%%|%.2f|%8.3f|%i]\n", 42, 42, -42, 0xBEEF, "tekst", "afgekapt", 'q', 7, 3.14159, -2.5, (int)-2147483647 - 1);
    for (i = 0; i < 64; i++) a[i] = i; int fout = 0;
    for (int d = 0; d < 9; d++) for (int s = 0; s < 9; s++) for (int n = 0; n < 40; n++) { memset(b, 99, 64); memcpy(b + d, a + s, n); for (i = 0; i < 64; i++) fout += b[i] != (i >= d && i < d + n ? s + i - d : 99); for (i = 0; i < 64; i++) b[i] = i; memmove(b + d, b + s, n); for (i = 0; i < 64; i++) fout += b[i] != (i >= d && i < d + n ? s + i - d : i); }
    printf("T geheugen %d, vergelijken %d %d %d, sprong %d\n", fout, strcmp("a", "b") < 0, !strcasecmp("Abc", "aBC"), strstr("quake rv", "rv") != 0, 0);
    if (!(i = setjmp(j))) longjmp(j, 7); printf("T terug met %d\n", i);
    /* 1: vierkant in perspectief met textuur, half buiten beeld; 2: achterkant; 3: gemengde kleuren; 4: klein vlak, dus een grover niveau */
    gv_begin(640, 480); gv_beeld_begin(); glViewport(0, 0, 640, 480); glMatrixMode(GL_PROJECTION); glLoadIdentity(); glFrustum(-4, 4, -3, 3, 4, 4096); glMatrixMode(GL_MODELVIEW); glLoadIdentity(); glTranslatef(0, 0, -20);
    glEnable(GL_DEPTH_TEST); glDepthFunc(GL_LEQUAL); glEnable(GL_CULL_FACE); glCullFace(GL_BACK); glEnable(GL_BLEND); glBlendFunc(GL_ZERO, GL_ONE_MINUS_SRC_COLOR);
    glTexEnvf(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE); glBindTexture(GL_TEXTURE_2D, 5); for (i = 0; i < 1024; i++) t[i] = 0xff000000u | i * 0x010307;
    glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_NEAREST); glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR); glTexImage2D(GL_TEXTURE_2D, 0, 3, 32, 32, 0, GL_RGBA, GL_UNSIGNED_BYTE, t); glTexImage2D(GL_TEXTURE_2D, 1, 3, 16, 16, 0, GL_RGBA, GL_UNSIGNED_BYTE, t); glTexImage2D(GL_TEXTURE_2D, 2, 3, 8, 8, 0, GL_RGBA, GL_UNSIGNED_BYTE, t);
#define VIER(x0, y0, x1, y1, s) do { glTexCoord2f(3, 4); glVertex3f(x0, y0, 0); glTexCoord2f(3 + s, 4); glVertex3f(x1, y0, 0); glTexCoord2f(3 + s, 4 + s); glVertex3f(x1, y1, 0); glTexCoord2f(3, 4 + s); glVertex3f(x0, y1, 0); } while (0)
    glBegin(GL_POLYGON); VIER(-5, -5, 5, 5, 1); glEnd(); beeld("proef1.fifo"); bord_bewaar("proef.mem", (void *)(VRT_MEM + 0x100000 + 3 * ((640 * 480 * 2 + 4095) & ~4095)), 2048 + 512);
    gv_beeld_begin(); glBegin(GL_POLYGON); VIER(5, -5, -5, 5, 1); glEnd(); glBegin(GL_POLYGON); VIER(50, -5, 60, 5, 1); glEnd(); beeld("proef2.fifo");
    gv_beeld_begin(); glDisable(GL_TEXTURE_2D); glBegin(GL_TRIANGLES); glColor3f(1, 0, 0); glVertex3f(0, 0, 0); glColor4f(0, 1, 0, .5f); glVertex3f(1, 0, 0); glColor4f(0, 0, 1, 2); glVertex3f(0, 1, 0); glEnd(); beeld("proef3.fifo");
    gv_beeld_begin(); glEnable(GL_TEXTURE_2D); glBegin(GL_QUADS); VIER(-.5f, -.5f, .5f, .5f, 1); glEnd(); beeld("proef4.fifo");
    gv_beeld_begin(); glBegin(GL_POLYGON); VIER(0, -5, 40, 5, 1); glEnd(); glRotatef(80, 0, 1, 0); glBegin(GL_POLYGON); VIER(-30, -5, 30, 5, 1); glEnd(); beeld("proef5.fifo");
    printf("KLAAR\n"); return 0;
}
