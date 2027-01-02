/* Memory diagnostic driver. One module and one bounded allocator per process. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(condition) do { \
    if (!(condition)) { fprintf(stderr, "line %d: %s\n", __LINE__, #condition); exit(1); } \
} while (0)

#ifdef CHECK_NATIVE
#include "stress.generated.c"
static gravity_aot_context context;
static gravity_aot_arena arena;
static gravity_lifetime *setup(const char *source) {
    (void)source;
    context = gravity_aot_context_init(100000);
    arena.capacity = 1024 * 1024;
    arena.buffer = malloc(arena.capacity);
    CHECK(arena.buffer);
    context.allocate = gravity_aot_arena_allocate;
    context.allocation_data = &arena;
    return gravity_aot_lifetime_state(&context);
}
static int64_t call(const char *name, int expected_error) {
    const gravity_aot_module *module = stress_get_module();
    context.fuel = 100000;
    context.error = 0;
    for (uint32_t i = 0; i < module->count; ++i) {
        const gravity_aot_export *entry = &module->exports[i];
        if (strcmp(entry->name, name)) continue;
        gravity_aot_value result = entry->call(&context, NULL, 0);
        CHECK((context.error != 0) == (expected_error != 0));
        CHECK(context.lifetime.error == (uint32_t)expected_error);
        CHECK(!context.depth && !context.callbacks);
        if (expected_error) return 0;
        CHECK(result.kind == GRAVITY_AOT_INT);
        return result.integer;
    }
    CHECK(0);
    return 0;
}
static void finish(void) {
    gravity_aot_lifetime_destroy(&context);
    free(arena.buffer);
}
#else
#include "gravity_compiler.h"
#include "gravity_core.h"
#include "gravity_macros.h"
#include "gravity_vm.h"
static gravity_vm *vm;
static gravity_delegate_t delegate;
static unsigned errors;
static void diagnostic(gravity_vm *sender, error_type_t type, const char *msg, error_desc_t where, void *data) {
    (void)sender; (void)type; (void)data;
    fprintf(stderr, "%u:%u: %s\n", where.lineno, where.colno, msg);
    ++errors;
}
static gravity_lifetime *setup(const char *path) {
    FILE *f = fopen(path, "rb");
    CHECK(f && !fseek(f, 0, SEEK_END));
    long n = ftell(f);
    CHECK(n > 0 && n < 1024 * 1024);
    rewind(f);
    char *source = calloc(1, (size_t)n + 1);
    CHECK(source && fread(source, 1, (size_t)n, f) == (size_t)n);
    fclose(f);
    delegate.error_callback = diagnostic;
    vm = gravity_vm_new(&delegate);
    gravity_compiler_t *compiler = gravity_compiler_create(&delegate);
    gravity_closure_t *module = gravity_compiler_run(compiler, source, (size_t)n, 0, true, true);
    CHECK(module && !errors);
    gravity_compiler_transfer(compiler, vm);
    gravity_compiler_free(compiler);
    gravity_gc_set_allocation_budget(vm, 2);
    gravity_vm_loadclosure(vm, module);
    CHECK(!errors);
    free(source);
    return gravity_vm_lifetime(vm);
}
static int64_t call(const char *name, int expected_error) {
    gravity_value_t fn = gravity_vm_getvalue(vm, name, (uint32_t)strlen(name));
    CHECK(VALUE_ISA_CLOSURE(fn));
    unsigned before = errors;
    bool ok = gravity_vm_runclosure(vm, VALUE_AS_CLOSURE(fn), VALUE_FROM_NULL, NULL, 0);
    CHECK(ok == !expected_error);
    CHECK(gravity_vm_lifetime(vm)->error == (uint32_t)expected_error);
    CHECK(errors == before + (expected_error != 0));
    CHECK(!gravity_vm_isaborted(vm));
    if (expected_error) return 0;
    gravity_value_t result = gravity_vm_result(vm);
    CHECK(VALUE_ISA_INT(result));
    gravity_gc_start(vm);
    return result.n;
}
static void finish(void) {
    gravity_vm_free(vm);
    gravity_core_free();
}
#endif

static void begin(uint32_t scope) {
#ifdef CHECK_NATIVE
    CHECK(scope == GL_FRAME ? gravity_aot_lifetime_begin_frame(&context) : gravity_aot_lifetime_begin_scene(&context));
#else
    CHECK(scope == GL_FRAME ? gravity_vm_lifetime_begin_frame(vm) : gravity_vm_lifetime_begin_scene(vm));
#endif
}
static void end(uint32_t scope) {
#ifdef CHECK_NATIVE
    if (scope == GL_FRAME) gravity_aot_lifetime_end_frame(&context);
    else gravity_aot_lifetime_end_scene(&context);
#else
    if (scope == GL_FRAME) gravity_vm_lifetime_end_frame(vm);
    else gravity_vm_lifetime_end_scene(vm);
#endif
}
static void retired(gravity_lifetime *owner, uint32_t scope, uint64_t old) {
    gl_region *region = gl_domain(owner, scope);
    CHECK(!region->generation && !region->roots && !region->slots && !region->live);
    if (old) {
        CHECK(!gl_resolve(owner, old) && owner->error == GL_EXPIRED);
        gl_clear_error(owner);
    }
}

int main(int argc, char **argv) {
    CHECK(argc == 2);
    gravity_lifetime *owner = setup(argv[1]);
    // Allow just the first list in a multi-allocation slot initializer.
    owner->limit = sizeof(gl_page) + sizeof(gl_node) + 2 * sizeof(gl_value);
    begin(GL_FRAME);
    call("partial", GL_BUDGET);
    CHECK(owner->requested > 0 && !owner->remaining && owner->reserved == owner->limit);
    CHECK(!owner->frame.live && !owner->frame.roots && !owner->frame.slots);
    end(GL_FRAME);
    owner->limit = 65536;
    begin(GL_FRAME);
    call("failed", GL_BOUNDS);
    end(GL_FRAME);
    retired(owner, GL_FRAME, 0);
    uint64_t previous = 0;
    int64_t total = 0;
    size_t reserved = 0;
    begin(GL_SCENE);
    for (int i = 0; i < 10000; ++i) {
        begin(GL_FRAME);
        int64_t result = call("main", GL_OK);
        CHECK(result == 16 * (1 + i % 100));
        total += result;
        CHECK(owner->frame.roots == 1 && owner->scene.roots == 1);
        CHECK(owner->frame.live && owner->scene.live);
        CHECK(owner->reserved <= owner->limit);
        if (!reserved) reserved = owner->reserved;
        CHECK(owner->reserved == reserved);
        if (previous) {
            CHECK(!gl_resolve(owner, previous) && owner->error == GL_EXPIRED);
            gl_clear_error(owner);
        }
        previous = owner->frame.slots->token;
        CHECK(gl_resolve(owner, previous));
        end(GL_FRAME);
        retired(owner, GL_FRAME, previous);
        if ((i + 1) % 100 == 0) {
            uint64_t scene = owner->scene.slots->token;
            end(GL_SCENE);
            retired(owner, GL_SCENE, scene);
            begin(GL_SCENE);
        }
    }
    end(GL_SCENE);
    CHECK(owner->scene.retirements == 101 && owner->frame.retirements == 10002);
    CHECK(total == 8080000);
    CHECK(!gl_live(owner));
    size_t peak = owner->peak;
    gl_destroy(owner);
    CHECK(!owner->reserved && !owner->frame.first && !owner->scene.first);
    finish();
    printf("frames=10000 replacements=100 sum=8080000 peak=%zu retained=%zu final_live=0 final_reserved=0 roots=0\n",
           peak, reserved);
    return 0;
}
