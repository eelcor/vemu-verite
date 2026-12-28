#pragma once
#include <stddef.h>
#include <stdarg.h>
typedef struct { const unsigned char *p; int lang, plek, bezet; } FILE;
#define EOF (-1)
#define SEEK_SET 0
#define SEEK_CUR 1
#define SEEK_END 2
extern FILE *stdout, *stderr, *stdin;
FILE *fopen(const char *, const char *); int fclose(FILE *); int fseek(FILE *, long, int); long ftell(FILE *);
size_t fread(void *, size_t, size_t, FILE *); size_t fwrite(const void *, size_t, size_t, FILE *);
int fgetc(FILE *); int feof(FILE *); int fflush(FILE *); int fprintf(FILE *, const char *, ...); int fscanf(FILE *, const char *, ...);
int printf(const char *, ...); int vprintf(const char *, va_list); int sprintf(char *, const char *, ...); int vsprintf(char *, const char *, va_list);
int snprintf(char *, size_t, const char *, ...); int vsnprintf(char *, size_t, const char *, va_list); int puts(const char *); int putchar(int);
#define getc fgetc
