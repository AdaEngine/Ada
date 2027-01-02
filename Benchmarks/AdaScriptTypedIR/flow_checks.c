#include "fixture.h"
#include <stdio.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "check %d: %s\n", __LINE__, #x); return 1; } } while (0)
static gravity_aot_function lookup(const char *name) {
    const gravity_aot_module *m = fixture_get_module();
    for (unsigned i=0; i<m->count; ++i)
        if (!strcmp(name,m->exports[i].name)) return m->exports[i].call;
    return NULL;
}

int main(void) {
    gravity_aot_function advance = lookup("advanceTicks"), sum = lookup("sumUntil");
    gravity_aot_function chain = lookup("chain"), nested = lookup("nested"), half = lookup("half");
    gravity_aot_function decide = lookup("decide"), spin = lookup("spin");
    CHECK(advance && sum && chain && nested && half && decide && spin);
    gravity_aot_callback marker = {0};
    unsigned char space[256];
    for (int i=0; i<10000; ++i) {
        int start = i%37-18, ticks=i%11-2;
        gravity_aot_value args[] = {gravity_aot_int(start),gravity_aot_int(ticks),gravity_aot_int(i%9-4)};
        gravity_aot_context ctx = gravity_aot_context_init(1000);
        gravity_aot_arena arena = {space, sizeof(space), 0};
        ctx.allocate=gravity_aot_arena_allocate; ctx.allocation_data=&arena;
        ctx.callbacks=&marker;
        gravity_aot_value r = advance(&ctx,args,2);
        int expected = start + (ticks>0 ? ticks+1 : 0);
        CHECK(r.kind==GRAVITY_AOT_INT && r.integer==expected);
        CHECK(ctx.fuel==(uint64_t)(998-2*(ticks>0?ticks:0)));
        r=chain(&ctx,args,2);
        CHECK(r.kind==GRAVITY_AOT_INT && r.integer==expected*2);
        int total=0, step=start<=ticks?1:-1;
        for (int k=start; k!=ticks; k+=step) total+=k;
        r=half(&ctx,args,2);
        CHECK(r.kind==GRAVITY_AOT_INT && r.integer==total);
        total=0;
        for (int k=start;; k+=step) {
            if (k==args[2].integer) break;
            total+=k;
            if (k==ticks) break;
        }
        r=sum(&ctx,args,3);
        CHECK(r.kind==GRAVITY_AOT_INT && r.integer==total);
        r=nested(&ctx,args,2);
        CHECK(r.kind==GRAVITY_AOT_INT && r.integer==(ticks>0?start+ticks*2:start));
        args[0]=gravity_aot_float(start*0.25);
        args[1]=gravity_aot_bool(ticks>0);
        r=decide(&ctx,args,2);
        CHECK(r.kind==GRAVITY_AOT_FLOAT && r.floating==(start==0?1.0:ticks>0?start*0.5:start*0.25));
        CHECK(!ctx.depth && !ctx.error && ctx.callbacks==&marker);
    }
    for (int i=0; i<20; ++i) {
        gravity_aot_context ctx=gravity_aot_context_init(i<10?i:12);
        ctx.callbacks=&marker;
        gravity_aot_value args[]={gravity_aot_int(10),gravity_aot_int(3),gravity_aot_int(42)};
        gravity_aot_arena arena={space,sizeof(space),1};
        ctx.allocate=gravity_aot_arena_allocate; ctx.allocation_data=&arena;
        gravity_aot_function f=advance;
        if (i==10) ctx.max_depth=1;
        if (i==11) { ctx.max_depth=1; args[1].integer=0; }
        if (i==12) f=spin;
        if (i==13) { f=half; arena.capacity=1; args[1]=args[0]; }
        if (i==14 || i==15) { f=half; args[0].integer=INT64_MIN; args[1].integer=INT64_MAX; if (i==15) ctx.fuel=1; }
        if (i==16) { f=chain; ctx.max_depth=2; }
        if (i==17) args[0]=gravity_aot_float(10);
        if (i==18) ctx.error=GRAVITY_AOT_MEMORY;
        if (i==19) { f=chain; ctx.fuel=9; }
        gravity_aot_value r=f(&ctx,args,2);
        if (i<8 || i==10 || i==12 || i==14 || i==15 || i==16 || i==19)
            CHECK(ctx.error==GRAVITY_AOT_LIMIT && r.kind==GRAVITY_AOT_NULL);
        if (i==8 || i==9) CHECK(!ctx.error && r.integer==14 && ctx.fuel==(unsigned)(i-8));
        if (i==11) CHECK(!ctx.error && r.integer==10);
        if (i==13 || i==18) CHECK(ctx.error==GRAVITY_AOT_MEMORY);
        if (i==17) CHECK(ctx.error==GRAVITY_AOT_TYPE);
        CHECK(!ctx.depth && ctx.callbacks==&marker && !ctx.lifetime.site);
        printf("%d %u %llu %zu\n",i,ctx.error,(unsigned long long)ctx.fuel,arena.used);
    }
    gravity_aot_function marked = lookup("marked"), no_frame = lookup("noFrame");
    CHECK(marked && no_frame);
    gravity_aot_value args[] = {gravity_aot_int(4), gravity_aot_int(1)};
    gravity_aot_context ctx = gravity_aot_context_init(2);
    marked(&ctx, args, 2);
    CHECK(ctx.error == GRAVITY_AOT_LIMIT && !ctx.lifetime.site);
    ctx = gravity_aot_context_init(8);
    no_frame(&ctx, args, 1);
    CHECK(ctx.error && ctx.lifetime.error && ctx.lifetime.site && !strcmp(ctx.lifetime.site, "markedList"));
    puts("10000 flow cases verified");
    return 0;
}
