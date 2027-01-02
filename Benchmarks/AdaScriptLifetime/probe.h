/* Force-include only in a separate diagnostic build of the original C units. */
#ifndef LIFETIME_DIAGNOSTIC_ALLOCATIONS
#define LIFETIME_DIAGNOSTIC_ALLOCATIONS
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

void *bench_malloc(size_t);
void *bench_calloc(size_t, size_t);
void *bench_realloc(void *, size_t);
#define malloc(n) bench_malloc(n)
#define calloc(n, size) bench_calloc(n, size)
#define realloc(p, size) bench_realloc(p, size)
#endif
