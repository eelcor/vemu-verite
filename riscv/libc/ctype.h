#pragma once
static inline int tolower(int c){return c>=65&&c<=90?c+32:c;}
static inline int toupper(int c){return c>=97&&c<=122?c-32:c;}
