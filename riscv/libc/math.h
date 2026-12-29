#pragma once
double asin(double), sin(double), cos(double), tan(double), atan(double), atan2(double, double), sqrt(double), pow(double, double), exp(double), log(double), floor(double), ceil(double), fabs(double), fmod(double, double);
#define M_PI 3.14159265358979323846
static inline float floorf(float x) { int i = (int)x; return x > -8388608.f && x < 8388608.f ? (float)(i - ((float)i > x)) : x; }
