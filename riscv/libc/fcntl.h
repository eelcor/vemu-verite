#pragma once
#define O_WRONLY 1
#define O_CREAT 64
#define O_APPEND 1024
static inline int open(const char *n, int v, ...) { return -1; }
