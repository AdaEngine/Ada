/* Freestanding host linked alongside the normal wasm32 export. */
#include "gravity_aot_runtime.h"
#include "gravity_aot_objects.h"

extern const gravity_aot_module *stress_get_module(void);

static union { uint64_t align; unsigned char bytes[65536]; } heap;

static const gravity_aot_export *entry(const gravity_aot_module *module, const char *name) {
    for (uint32_t i = 0; i < module->count; ++i) {
        const char *left = module->exports[i].name, *right = name;
        while (*left && *left == *right) { ++left; ++right; }
        if (*left == *right) return &module->exports[i];
    }
    return NULL;
}

#define VERIFY(value) do { if (!(value)) return -__LINE__; } while (0)

__attribute__((export_name("check_lifetimes")))
int check_lifetimes(void) {
    const gravity_aot_module *module = stress_get_module();
    VERIFY(module->abi_version == GRAVITY_AOT_ABI_VERSION && module->contract_version == GRAVITY_LIFETIME_ABI);
    const gravity_aot_export *main = entry(module, "main"), *partial = entry(module, "partial");
    VERIFY(main && partial && module->uses_regions);
    gravity_aot_arena arena = {heap.bytes, sizeof heap.bytes, 0};
    gravity_aot_context ctx = gravity_aot_context_init(100000);
    ctx.allocate = gravity_aot_arena_allocate;
    ctx.allocation_data = &arena;
    gravity_lifetime *owner = gravity_aot_lifetime_state(&ctx);
    owner->limit = sizeof(gl_page) + sizeof(gl_node) + 2 * sizeof(gl_value);
    VERIFY(gravity_aot_lifetime_begin_frame(&ctx));
    partial->call(&ctx, NULL, 0);
    VERIFY(ctx.error && owner->error == GL_BUDGET && !owner->frame.live && !owner->frame.roots);
    gravity_aot_lifetime_end_frame(&ctx);
    ctx.error = 0;
    owner->limit = sizeof heap.bytes;
    VERIFY(gravity_aot_lifetime_begin_scene(&ctx));
    int sum = 0;
    uint64_t previous = 0;
    size_t reserved = 0;
    for (int i = 0; i < 10000; ++i) {
        ctx.fuel = 100000;
        VERIFY(gravity_aot_lifetime_begin_frame(&ctx));
        gravity_aot_value result = main->call(&ctx, NULL, 0);
        VERIFY(!ctx.error && !ctx.depth && !ctx.callbacks && result.kind == GRAVITY_AOT_INT);
        VERIFY(result.integer == 16 * (1 + i % 100));
        sum += (int)result.integer;
        if (!i) reserved = arena.used;
        VERIFY(arena.used == reserved && owner->reserved == reserved);
        VERIFY(owner->frame.roots == 1 && owner->scene.roots == 1);
        if (previous) {
            VERIFY(!gl_resolve(owner, previous) && owner->error == GL_EXPIRED);
            gl_clear_error(owner);
        }
        previous = owner->frame.slots->token;
        gravity_aot_lifetime_end_frame(&ctx);
        VERIFY(!owner->frame.roots && !owner->frame.live);
        if ((i + 1) % 100 == 0) {
            gravity_aot_lifetime_end_scene(&ctx);
            VERIFY(!owner->scene.roots && !owner->scene.live);
            VERIFY(gravity_aot_lifetime_begin_scene(&ctx));
        }
    }
    gravity_aot_lifetime_destroy(&ctx);
    VERIFY(!gl_live(owner) && !owner->reserved && owner->scene.retirements == 101);
    return sum;
}
