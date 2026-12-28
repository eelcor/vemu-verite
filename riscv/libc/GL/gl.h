#pragma once
/* Het stukje OpenGL dat GLQuake gebruikt; gl_verite.c voert het uit op de Verite. */
typedef unsigned GLenum; typedef float GLfloat; typedef int GLint; typedef int GLsizei; typedef unsigned char GLubyte; typedef unsigned GLuint; typedef double GLdouble; typedef float GLclampf; typedef void GLvoid; typedef unsigned char GLboolean;
enum { GL_ZERO = 0, GL_ONE = 1, GL_TRIANGLES = 4, GL_TRIANGLE_STRIP, GL_TRIANGLE_FAN, GL_QUADS, GL_QUAD_STRIP, GL_POLYGON, GL_LINES = 1,
    GL_NEVER = 0x200, GL_LESS, GL_EQUAL, GL_LEQUAL, GL_GREATER, GL_NOTEQUAL, GL_GEQUAL, GL_ALWAYS,
    GL_SRC_COLOR = 0x300, GL_ONE_MINUS_SRC_COLOR, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_DST_ALPHA, GL_ONE_MINUS_DST_ALPHA, GL_DST_COLOR, GL_ONE_MINUS_DST_COLOR,
    GL_FRONT = 0x404, GL_BACK, GL_FRONT_AND_BACK = 0x408, GL_CULL_FACE = 0xB44, GL_FOG = 0xB60, GL_FOG_DENSITY = 0xB62, GL_FOG_START, GL_FOG_END, GL_FOG_MODE, GL_FOG_COLOR,
    GL_DEPTH_TEST = 0xB71, GL_MODELVIEW_MATRIX = 0xBA6, GL_ALPHA_TEST = 0xBC0, GL_BLEND = 0xBE2, GL_PERSPECTIVE_CORRECTION_HINT = 0xC50, GL_TEXTURE_2D = 0xDE1,
    GL_DONT_CARE = 0x1100, GL_FASTEST, GL_NICEST, GL_UNSIGNED_BYTE = 0x1401, GL_MODELVIEW = 0x1700, GL_PROJECTION,
    GL_COLOR_INDEX = 0x1900, GL_ALPHA = 0x1906, GL_RGB, GL_RGBA, GL_LUMINANCE, GL_FLAT = 0x1D00, GL_SMOOTH, GL_REPLACE = 0x1E01, GL_MODULATE = 0x2100, GL_DECAL,
    GL_TEXTURE_ENV_MODE = 0x2200, GL_TEXTURE_ENV = 0x2300, GL_NEAREST = 0x2600, GL_LINEAR, GL_NEAREST_MIPMAP_NEAREST = 0x2700, GL_LINEAR_MIPMAP_NEAREST, GL_NEAREST_MIPMAP_LINEAR, GL_LINEAR_MIPMAP_LINEAR,
    GL_TEXTURE_MAG_FILTER = 0x2800, GL_TEXTURE_MIN_FILTER, GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T, GL_FILL = 0x1B02, GL_REPEAT = 0x2901, GL_INTENSITY = 0x8049, GL_RGBA4 = 0x8056,
    GL_DEPTH_BUFFER_BIT = 0x100, GL_COLOR_BUFFER_BIT = 0x4000 };
void glAlphaFunc(GLenum, GLclampf), glBegin(GLenum), glBindTexture(GLenum, GLuint), glBlendFunc(GLenum, GLenum), glClear(unsigned), glClearColor(float, float, float, float), glColor3f(float, float, float), glColor3ubv(const GLubyte *),
    glColor4f(float, float, float, float), glColor4fv(const float *), glCullFace(GLenum), glDepthFunc(GLenum), glDepthMask(int), glDepthRange(float, float), glDisable(GLenum), glDrawBuffer(GLenum), glEnable(GLenum), glEnd(void), glFinish(void),
    glFogf(GLenum, float), glFogfv(GLenum, const float *), glFogi(GLenum, int), glFrustum(double, double, double, double, double, double), glGetFloatv(GLenum, float *), glHint(GLenum, GLenum), glLoadIdentity(void), glLoadMatrixf(const float *),
    glMatrixMode(GLenum), glOrtho(double, double, double, double, double, double), glPolygonMode(GLenum, GLenum), glPopMatrix(void), glPushMatrix(void), glReadBuffer(GLenum), glReadPixels(int, int, int, int, GLenum, GLenum, void *),
    glRotatef(float, float, float, float), glScalef(float, float, float), glShadeModel(GLenum), glTexCoord2f(float, float), glTexCoord2fv(const float *), glTexEnvf(GLenum, GLenum, float), glTexParameterf(GLenum, GLenum, float),
    glTexImage2D(GLenum, int, int, int, int, int, GLenum, GLenum, const void *), glTexSubImage2D(GLenum, int, int, int, int, int, GLenum, GLenum, const void *), glTranslatef(float, float, float),
    glVertex2f(float, float), glVertex3f(float, float, float), glVertex3fv(const float *), glViewport(int, int, int, int);
