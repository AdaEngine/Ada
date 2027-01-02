#include "fixture.h"
#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "check at %d: %s\n", __LINE__, #x); return 1; } } while (0)

static uint64_t next(uint64_t *state) {
    *state = *state * UINT64_C(6364136223846793005) + 1;
    return *state;
}

int main(void) {
    const gravity_aot_module *module = fixture_get_module();
    CHECK(module && module->abi_version == 4 && module->contract_version == 1);
    gravity_aot_function damage = NULL, adjusted = NULL, loop = NULL;
    for (uint32_t i = 0; i < module->count; ++i) {
        const gravity_aot_export *fn = &module->exports[i];
        const gravity_aot_declaration *d = fn->declaration;
        printf("%s %u %u %u %u\n", fn->name, fn->arity, d->fileid, d->line, d->column);
        for (uint32_t j = 0; j < d->parameter_count; ++j) {
            printf("%s %s\n", d->parameters[j].name, d->parameters[j].type_name ? d->parameters[j].type_name : "-");
        }
        if (!strcmp(fn->name, "damage")) damage = fn->call;
        if (!strcmp(fn->name, "adjusted")) adjusted = fn->call;
        if (!strcmp(fn->name, "countDown")) loop = fn->call;
    }
    CHECK(damage && adjusted && loop);
    uint64_t state = 98;
    const uint64_t edges[] = {INT64_MAX, INT64_MIN, 0, UINT64_MAX, 1, 2, 20, 3};
    for (unsigned i = 0; i < 10064; ++i) {
        uint64_t a = i < 64 ? edges[i / 8] : next(&state);
        uint64_t b = i < 64 ? edges[i % 8] : next(&state);
        uint64_t c = next(&state);
        gravity_aot_value args[] = {gravity_aot_int((int64_t)a), gravity_aot_int((int64_t)b), gravity_aot_int((int64_t)c)};
        gravity_aot_context ctx = gravity_aot_context_init(2);
        gravity_aot_value r = damage(&ctx, args, 2);
        CHECK(r.kind == GRAVITY_AOT_INT && (uint64_t)r.integer == a - b);
        r = adjusted(&ctx, args, 3);
        CHECK(r.kind == GRAVITY_AOT_INT && (uint64_t)r.integer == a * b + 7 - c - a);
        CHECK(!ctx.error && !ctx.fuel && !ctx.depth && !ctx.callbacks);
    }
    gravity_aot_value args[] = {gravity_aot_int(20), gravity_aot_int(7)};
    gravity_aot_context ok = gravity_aot_context_init(100);
    CHECK(damage(&ok, args, 2).integer == 13);
    CHECK(loop(&ok, args, 1).integer == 0 && !ok.error);
    CHECK(damage(NULL, args, 2).kind == GRAVITY_AOT_NULL);
    for (int i = 0; i < 9; ++i) {
        gravity_aot_context ctx = gravity_aot_context_init(i == 0 ? 0 : 7);
        gravity_aot_callback marker = {0};
        ctx.callbacks = &marker;
        if (i == 1) ctx.max_depth = 0;
        if (i == 2) ctx.abi_version = 3;
        if (i == 3) ctx.error = GRAVITY_AOT_MEMORY;
        if (i == 6) args[0] = gravity_aot_bool(1);
        if (i == 7) args[0] = gravity_aot_float(2);
        if (i == 8) args[0] = gravity_aot_null();
        gravity_aot_value result = damage(&ctx, i == 4 ? NULL : args, i == 5 ? 1 : 2);
        CHECK(result.kind == GRAVITY_AOT_NULL && ctx.error && ctx.callbacks == &marker && !ctx.depth);
        printf("%d %u %" PRIu64 "\n", i, ctx.error, ctx.fuel);
    }
    puts("10064 tuples verified");
    return 0;
}
