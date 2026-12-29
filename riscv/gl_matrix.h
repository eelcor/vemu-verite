/* De matrices van OpenGL, voor gl_verite.c en pc/quake/gl_voodoo2.c. MAT_ANDERS() komt voor elke verandering. */
/* ---- matrices ---- */
static float mv[32][16], pr[16], mvp[16]; static int top, modus = GL_MODELVIEW, vuil = 1;
#ifndef MAT_ANDERS
#define MAT_ANDERS()
#endif
static float *mat(void) { MAT_ANDERS(); vuil = 1; return modus == GL_PROJECTION ? pr : mv[top]; }
static void maal(float *r, const float *a, const float *b) {
    float t[16]; for (int k = 0; k < 4; k++) for (int i = 0; i < 4; i++) t[k * 4 + i] = a[i] * b[k * 4] + a[4 + i] * b[k * 4 + 1] + a[8 + i] * b[k * 4 + 2] + a[12 + i] * b[k * 4 + 3];
    memcpy(r, t, sizeof t);
}
void glMatrixMode(GLenum m) { modus = m; }
void glLoadIdentity(void) { float *m = mat(); memset(m, 0, 64); m[0] = m[5] = m[10] = m[15] = 1; }
void glLoadMatrixf(const float *a) { memcpy(mat(), a, 64); }
void glPushMatrix(void) { memcpy(mv[top + 1], mv[top], 64); top++; }
void glPopMatrix(void) { MAT_ANDERS(); top--; vuil = 1; }
void glGetFloatv(GLenum w, float *d) { if (w == GL_MODELVIEW_MATRIX) memcpy(d, mv[top], 64); }
void glTranslatef(float x, float y, float z) { float *m = mat(); for (int i = 0; i < 4; i++) m[12 + i] += m[i] * x + m[4 + i] * y + m[8 + i] * z; }
void glScalef(float x, float y, float z) { float *m = mat(); for (int i = 0; i < 4; i++) { m[i] *= x; m[4 + i] *= y; m[8 + i] *= z; } }
void glRotatef(float h, float x, float y, float z) {
    if (h == 0) return;
    float s = sin(h * (M_PI / 180)), c = cos(h * (M_PI / 180)), l = sqrt(x * x + y * y + z * z), o = 1 - c; if (l == 0) return; x /= l; y /= l; z /= l;
    float r[16] = { x * x * o + c, y * x * o + z * s, x * z * o - y * s, 0, x * y * o - z * s, y * y * o + c, y * z * o + x * s, 0, x * z * o + y * s, y * z * o - x * s, z * z * o + c, 0, 0, 0, 0, 1 }, *m = mat();
    maal(m, m, r);
}
void glFrustum(double l, double r, double b, double t, double n, double f) {
    float k[16] = { 2 * n / (r - l), 0, 0, 0, 0, 2 * n / (t - b), 0, 0, (r + l) / (r - l), (t + b) / (t - b), -(f + n) / (f - n), -1, 0, 0, -2 * f * n / (f - n), 0 }, *m = mat(); maal(m, m, k);
}
void glOrtho(double l, double r, double b, double t, double n, double f) {
    float k[16] = { 2 / (r - l), 0, 0, 0, 0, 2 / (t - b), 0, 0, 0, 0, -2 / (f - n), 0, -(r + l) / (r - l), -(t + b) / (t - b), -(f + n) / (f - n), 1 }, *m = mat(); maal(m, m, k);
}
