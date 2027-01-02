/* One process, one backend, one workload. No compilation or oracle in the timed interval. */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>
#include <psapi.h>

#ifdef BENCH_NATIVE
#include "micro.h"
#include "gravity_aot_objects.h"
#define BACKEND "aot"
#else
#include "gravity_compiler.h"
#include "gravity_core.h"
#include "gravity_macros.h"
#include "gravity_vm.h"
#define BACKEND "vm"
#endif

static uint64_t requests, requested, managed, capacity, used, high, reserved, live;
static uint32_t previous, pause_count;
static double pauses[4096], gc_ms, reset_ms;
static int accounting, failed;

static double now(void) {
    LARGE_INTEGER tick, frequency;
    QueryPerformanceCounter(&tick);
    QueryPerformanceFrequency(&frequency);
    return 1000.0 * tick.QuadPart / frequency.QuadPart;
}

static void memory_sample(const char *point) {
    PROCESS_MEMORY_COUNTERS p = {0};
    if (!GetProcessMemoryInfo(GetCurrentProcess(), &p, sizeof(p))) exit(17);
    fprintf(stderr, "memory,%s,%llu,%llu,%llu,%llu\n", point,
            (unsigned long long)p.WorkingSetSize, (unsigned long long)p.PeakWorkingSetSize,
            (unsigned long long)p.PagefileUsage, (unsigned long long)p.PeakPagefileUsage);
}

static void *counted(void *p, size_t size) {
    if (p) { ++requests; requested += size; }
    return p;
}

void *bench_malloc(size_t size) { return counted(malloc(size), size); }
void *bench_calloc(size_t n, size_t size) { return counted(calloc(n, size), n * size); }
void *bench_realloc(void *ptr, size_t size) { return counted(realloc(ptr, size), size); }

#ifdef BENCH_NATIVE
static gravity_aot_arena arena;
static gravity_aot_context ctx;
static const gravity_aot_export *entry;

static void *allocate(void *data, size_t size) {
    return counted(gravity_aot_arena_allocate(data, size), size);
}

static void setup(const char *path, const char *name) {
    (void)path;
    const gravity_aot_module *module = micro_get_module();
    if (!module || module->abi_version != GRAVITY_AOT_ABI_VERSION) exit(20);
    for (uint32_t i = 0; i < module->count; ++i) {
        if (!strcmp(module->exports[i].name, name)) entry = &module->exports[i];
    }
    if (!entry || !entry->call || entry->arity != 0) exit(21);
    capacity = arena.capacity = 64u << 20;
    arena.buffer = malloc(capacity);
    if (!arena.buffer) exit(22);
    fprintf(stderr, "abi,%u,limit,%" PRIu64 "\n", module->abi_version, capacity);
}

static void prepare(int continuous) {
    if (!continuous) arena.used = 0;
    if (!ctx.abi_version) ctx = gravity_aot_context_init(10000000);
    ctx.fuel = 10000000;
    ctx.depth = ctx.error = 0;
    ctx.allocate = allocate;
    ctx.allocation_data = &arena;
}

static int64_t invoke(void) {
#ifdef GRAVITY_LIFETIME_ABI
    if (!gravity_aot_lifetime_begin_frame(&ctx)) exit(23);
#endif
    gravity_aot_value value = entry->call(&ctx, NULL, 0);
#ifdef GRAVITY_LIFETIME_ABI
    double start = now();
    gravity_aot_lifetime_end_frame(&ctx);
    reset_ms = now() - start;
    used = gravity_aot_lifetime_used(&ctx);
    high = gravity_aot_lifetime_peak(&ctx);
    reserved = gravity_aot_lifetime_reserved(&ctx);
#endif
    live = arena.used;
    if (ctx.error == GRAVITY_AOT_MEMORY) { failed = 1; return 0; }
    if (ctx.error || value.kind != GRAVITY_AOT_INT) {
        fprintf(stderr, "native error %u kind %u\n", ctx.error, value.kind);
        exit(24);
    }
    return value.integer;
}

static void finish(void) {
#ifdef GRAVITY_LIFETIME_ABI
    gravity_aot_lifetime_destroy(&ctx);
#endif
    free(arena.buffer);
}
#else
static gravity_vm *vm;
static gravity_closure_t *entry;
static gravity_delegate_t delegate;

static void diagnostic(gravity_vm *sender, error_type_t type, const char *msg, error_desc_t where, void *data) {
    (void)sender; (void)data;
    fprintf(stderr, "Gravity %d at %u:%u: %s\n", type, where.lineno, where.colno, msg);
    failed = 1;
}

static void stats(double total, double mark, double sweep, uint32_t before, uint32_t after,
                  gravity_int_t old_bytes, gravity_int_t new_bytes) {
    (void)mark; (void)sweep; (void)old_bytes; (void)new_bytes;
    if (accounting) {
        if (before < previous) exit(31);
        managed += before - previous;
    }
    previous = after;
    if (pause_count >= sizeof(pauses) / sizeof(*pauses)) exit(32);
    pauses[pause_count++] = total;
    gc_ms += total;
}

static void setup(const char *path, const char *name) {
    FILE *f = fopen(path, "rb");
    if (!f || fseek(f, 0, SEEK_END)) exit(33);
    long n = ftell(f);
    if (n <= 0 || n > 1024 * 1024) exit(34);
    rewind(f);
    char *source = calloc(1, (size_t)n + 1);
    if (!source || fread(source, 1, (size_t)n, f) != (size_t)n) exit(35);
    fclose(f);
    delegate.error_callback = diagnostic;
    vm = gravity_vm_new(&delegate);
    gravity_gc_set_allocation_budget(vm, 4096);
    gravity_compiler_t *compiler = gravity_compiler_create(&delegate);
    gravity_closure_t *module = gravity_compiler_run(compiler, source, (size_t)n, 0, true, false);
    if (!module || failed) exit(36);
    gravity_compiler_transfer(compiler, vm);
    gravity_compiler_free(compiler);
    gravity_vm_loadclosure(vm, module);
    free(source);
    gravity_value_t fn = gravity_vm_getvalue(vm, name, (uint32_t)strlen(name));
    if (failed || !VALUE_ISA_CLOSURE(fn)) exit(37);
    entry = VALUE_AS_CLOSURE(fn);
    fprintf(stderr, "budget,4096,threshold,%lld,minimum,%lld,max_block,%lld\n",
            (long long)gravity_vm_get(vm, GRAVITY_VM_GCTHRESHOLD).n,
            (long long)gravity_vm_get(vm, GRAVITY_VM_GCMINTHRESHOLD).n,
            (long long)gravity_vm_maxmemblock(vm));
    gravity_gc_set_statistics_callback(stats);
}

static void prepare(int continuous) {
    (void)continuous;
#ifdef BENCH_ACCOUNTING
    accounting = 0;
    gravity_gc_start(vm);
    accounting = 1;
#endif
}

static int64_t invoke(void) {
#ifdef GRAVITY_LIFETIME_ABI
    if (!gravity_vm_lifetime_begin_frame(vm)) exit(38);
#endif
    bool ok = gravity_vm_runclosure(vm, entry, VALUE_FROM_NULL, NULL, 0);
    gravity_value_t value = gravity_vm_result(vm);
#ifdef GRAVITY_LIFETIME_ABI
    double start = now();
    gravity_vm_lifetime_end_frame(vm);
    reset_ms = now() - start;
    used = gravity_vm_lifetime_used(vm);
    high = gravity_vm_lifetime_peak(vm);
    reserved = gravity_vm_lifetime_reserved(vm);
#endif
    if (failed || !ok || !VALUE_ISA_INT(value)) exit(39);
    return value.n;
}

static void finish(void) {
    gravity_gc_set_statistics_callback(NULL);
    gravity_vm_free(vm);
    gravity_core_free();
}
#endif

int main(int argc, char **argv) {
    if (argc != 6) return 2;
    const char *name = argv[2];
    int warm = atoi(argv[3]), samples = atoi(argv[4]), continuous = atoi(argv[5]);
    int work = !strcmp(name, "direct") || !strcmp(name, "captured") || !strcmp(name, "skipped") ? 10000 : 100000;
    memory_sample("before");
    double startup = now();
    setup(argv[1], name);
    fprintf(stderr, "startup_ms,%.9f\n", now() - startup);
    puts("backend,case,index,result,work,ms,collections,gc_ms,reset_ms,requests,requested,managed,live,used,high,reserved,pauses");
    for (int i = 1 - warm; i <= samples; ++i) {
        prepare(continuous);
        requests = requested = managed = pause_count = 0;
        gc_ms = reset_ms = 0;
        double start = now();
        int64_t value = invoke();
        double elapsed = now() - start;
        if (failed) {
            if (!continuous) return 3;
            fprintf(stderr, "limit,%d,%" PRIu64 "\n", i, live);
            break;
        }
        uint32_t count = pause_count;
        double total = gc_ms;
        uint64_t calls = requests, bytes = requested;
#ifdef BENCH_ACCOUNTING
        gravity_gc_start(vm);
        accounting = 0;
#endif
        printf("%s,%s,%d,%" PRId64 ",%d,%.9f,%u,%.9f,%.9f,%" PRIu64 ",%" PRIu64 ",%" PRIu64
               ",%" PRIu64 ",%" PRIu64 ",%" PRIu64 ",%" PRIu64 ",",
               BACKEND, name, i, value, work, elapsed, count, total, reset_ms, calls, bytes, managed,
               live, used, high, reserved);
        for (uint32_t j = 0; j < count; ++j) printf("%s%.9f", j ? "|" : "", pauses[j]);
        putchar('\n');
    }
    memory_sample("active");
    finish();
    memory_sample("after");
    return 0;
}
