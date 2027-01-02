#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include "frame.h"

enum { calls = 100000, warmup = 12, samples = 100 };
static gravity_aot_value inputs[calls][3];

int main(void) {
    const gravity_aot_module *module = frame_get_module();
    gravity_aot_function fn = NULL;
    for (uint32_t i = 0; i < module->count; ++i) {
        if (strcmp(module->exports[i].name, "advance") == 0) fn = module->exports[i].call;
    }
    LARGE_INTEGER hz, start, end;
    if (!fn || !QueryPerformanceFrequency(&hz)) return 1;
    int64_t expected = 0;
    for (int i = 0; i < calls; ++i) {
        int attack = (i * 13 + 19) % 512;
        int armor = (i * 7 + 3) % 211;
        inputs[i][0] = gravity_aot_float(attack + 0.5);
        inputs[i][1] = gravity_aot_float(-0.5);
        inputs[i][2] = gravity_aot_int(armor * 2 + 1);
        expected += attack - armor;
    }
    puts("index,result,work,ms");
    for (int n = 1 - warmup; n <= samples; ++n) {
        gravity_aot_context ctx = gravity_aot_context_init(calls);
        double sum = 0;
        QueryPerformanceCounter(&start);
        for (int i = 0; i < calls; ++i) {
            sum += fn(&ctx, inputs[i], 3).floating;
        }
        QueryPerformanceCounter(&end);
        if (sum != expected || ctx.error || ctx.fuel || ctx.depth || ctx.callbacks) return 2;
        printf("%d,%lld,%d,%.9f\n", n, (long long)sum, calls,
               (end.QuadPart - start.QuadPart) * 1000.0 / hz.QuadPart);
    }
    return 0;
}
