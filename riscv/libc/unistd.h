#pragma once
static inline int close(int f) { return -1; }
static inline int write(int f, const void *d, int n) { return n; }
static inline int unlink(const char *n) { return -1; }
