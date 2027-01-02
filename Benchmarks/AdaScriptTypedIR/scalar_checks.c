#include "fixture.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "check %d: %s\n", __LINE__, #x); return 1; } } while (0)

static gravity_aot_function lookup(const char *name) {
    const gravity_aot_module *module = fixture_get_module();
    for (uint32_t i = 0; i < module->count; ++i) {
        if (!strcmp(module->exports[i].name, name)) return module->exports[i].call;
    }
    return NULL;
}

static int same(gravity_aot_value actual, double expected) {
    return actual.kind == GRAVITY_AOT_FLOAT &&
        ((isnan(actual.floating) && isnan(expected)) ||
         !memcmp(&actual.floating, &expected, sizeof(double)));
}

static int truth(gravity_aot_value value, int expected) {
    return value.kind == GRAVITY_AOT_BOOL && value.integer == expected;
}

int main(void) {
    gravity_aot_function move = lookup("advance"), hit = lookup("canHit"), wrap = lookup("wrapped");
    gravity_aot_function update = lookup("updateValue"), toggle = lookup("toggle"), eq = lookup("equal");
    gravity_aot_function compare[] = {lookup("lt"),lookup("le"),lookup("gt"),lookup("ge"),lookup("eq"),lookup("ne")};
    gravity_aot_function mixed = lookup("mixed"), flag = lookup("flag"), opposite = lookup("opposite");
    gravity_aot_function less = lookup("selfLess"), sameFlag = lookup("sameFlag"), unordered = lookup("unordered");
    CHECK(move && hit && wrap && update && toggle && eq);
    CHECK(mixed && flag && opposite && less && sameFlag && unordered);
    const double edges[] = {0.0, -0.0, 0x1p-1074, -0x1p-1074, INFINITY, -INFINITY, NAN,
                            0x1.fffffffffffffp1023, 0x1.0000000000001p0, -1.0, 0x1p53};
    const int64_t integers[] = {INT64_MIN, INT64_MAX, 0, 1, -1, 9007199254740993LL, -9007199254740993LL};
    uint64_t seed = 100;
    gravity_aot_callback marker = {0};
    for (int i = 0; i < 10121; ++i) {
        seed = seed * UINT64_C(6364136223846793005) + 1;
        double x = i < 121 ? edges[i/11] : (int32_t)seed * 0.125;
        double y = i < 121 ? edges[i%11] : (int32_t)(seed >> 32) * 0.0625;
        int64_t n = i < 121 ? integers[i%7] : (int64_t)seed;
        if (i == 121) { x = -0x1p54; y = 0x1.0000000000001p0; n = 18014398509481980LL; }
        gravity_aot_context ctx = gravity_aot_context_init(19);
        ctx.callbacks = &marker;
        gravity_aot_value args[] = {gravity_aot_float(x), gravity_aot_float(y), gravity_aot_int(n)};
        volatile double product = y * (double)n;
        CHECK(same(move(&ctx,args,3), x + product));
        volatile double previous = x * y;
        CHECK(same(update(&ctx,args,2), -(previous - 0.25)));
        int expected[] = {x<y, x<=y, x>y, x>=y, x==y, x!=y};
        for (int k = 0; k < 6; ++k) CHECK(compare[k] && truth(compare[k](&ctx,args,2), expected[k]));
        CHECK(truth(unordered(&ctx,args,1),isnan(x) != 0));
        args[0] = gravity_aot_int(n);
        CHECK(truth(less(&ctx,args,1),0));
        CHECK(truth(mixed(&ctx,args,2),(double)n < y));
        gravity_aot_value neg = opposite(&ctx,args,1);
        CHECK(neg.kind == GRAVITY_AOT_INT && (uint64_t)neg.integer == 0 - (uint64_t)n);
        int64_t inc = (int64_t)((uint64_t)n + 1);
        CHECK(same(wrap(&ctx,args,2), (double)inc + y));
        args[0] = gravity_aot_bool(i & 1);
        args[1] = gravity_aot_int(0);
        CHECK(truth(hit(&ctx,args,3), (i & 1) && (int64_t)(0 - (uint64_t)n) > 0));
        args[1] = gravity_aot_bool(i & 2);
        CHECK(truth(toggle(&ctx,args,2), !(i & 1) || (i & 2)));
        CHECK(truth(flag(&ctx,args,1),i & 1));
        CHECK(truth(sameFlag(&ctx,args,1),1));
        CHECK(truth(eq(&ctx,args,2),(i & 1) == ((i >> 1) & 1)));
        args[0].integer = 2;
        CHECK(truth(eq(&ctx,args,2), 0));
        CHECK(!ctx.error && !ctx.fuel && !ctx.depth && ctx.callbacks == &marker);
    }
    gravity_aot_value pair[] = {gravity_aot_float(10),gravity_aot_float(1.5),gravity_aot_int(4)};
    gravity_aot_context ctx = gravity_aot_context_init(6);
    CHECK(same(move(&ctx,pair,3),16.0));
    pair[2].integer = -2;
    CHECK(same(move(&ctx,pair,3),7.0));
    pair[0] = gravity_aot_bool(1); pair[1] = gravity_aot_int(20); pair[2] = gravity_aot_int(7);
    CHECK(truth(hit(&ctx,pair,3),1));
    pair[0] = gravity_aot_bool(0);
    CHECK(truth(hit(&ctx,pair,3),0));
    pair[0] = gravity_aot_bool(1); pair[1] = pair[2];
    CHECK(truth(hit(&ctx,pair,3),0));
    pair[0] = gravity_aot_int(10); pair[1] = gravity_aot_float(1.5);
    CHECK(move(&ctx,pair,3).kind == GRAVITY_AOT_NULL && ctx.error == GRAVITY_AOT_TYPE);
    puts("10121 scalar tuples verified");
    return 0;
}
