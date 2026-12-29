#pragma once
#include <stddef.h>
void exit(int) __attribute__((noreturn)); void abort(void) __attribute__((noreturn)); int abs(int); int rand(void); void srand(unsigned); int atoi(const char *); double atof(const char *);
void *malloc(size_t); void free(void *); void *calloc(size_t, size_t); void *realloc(void *, size_t); char *getenv(const char *);
#define RAND_MAX 0x7fff
