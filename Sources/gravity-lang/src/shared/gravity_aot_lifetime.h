#ifndef GRAVITY_AOT_LIFETIME_H
#define GRAVITY_AOT_LIFETIME_H

/* The host may install a separate, bounded page allocator. Otherwise these
 * pages come out of the same arena as ordinary objects. The arena must outlive
 * the context, including its retained pages between frames. */
static inline void gravity_aot_lifetime_error(gravity_aot_context *c) {
    switch (c->lifetime.error) {
        case GL_BUDGET: gravity_aot_error(c,GRAVITY_AOT_MEMORY); break;
        case GL_UNAVAILABLE:
        case GL_EXPIRED: gravity_aot_error(c,GRAVITY_AOT_STALE_HANDLE); break;
        case GL_OVERFLOW: gravity_aot_error(c,GRAVITY_AOT_LIMIT); break;
        default: gravity_aot_error(c,GRAVITY_AOT_TYPE); break;
    }
}
static inline gravity_lifetime *gravity_aot_lifetime_state(gravity_aot_context *c) { return &c->lifetime; }
static inline int gravity_aot_lifetime_begin(gravity_aot_context *c,uint32_t scope) {
    if (!c->lifetime.allocate) {
        c->lifetime.allocate=c->allocate;
        c->lifetime.user=c->allocation_data;
    }
    if (gl_begin(&c->lifetime,scope)) return 1;
    gravity_aot_lifetime_error(c);
    return 0;
}
static inline int gravity_aot_lifetime_begin_frame(gravity_aot_context *c) {
    return gravity_aot_lifetime_begin(c,GL_FRAME);
}
static inline int gravity_aot_lifetime_begin_scene(gravity_aot_context *c) {
    return gravity_aot_lifetime_begin(c,GL_SCENE);
}
static inline void gravity_aot_lifetime_end_frame(gravity_aot_context *c) { gl_end(&c->lifetime,GL_FRAME); }
static inline void gravity_aot_lifetime_end_scene(gravity_aot_context *c) { gl_end(&c->lifetime,GL_SCENE); }
static inline size_t gravity_aot_lifetime_used(const gravity_aot_context *c) { return gl_live(&c->lifetime); }
static inline size_t gravity_aot_lifetime_peak(const gravity_aot_context *c) { return c->lifetime.peak; }
static inline size_t gravity_aot_lifetime_reserved(const gravity_aot_context *c) { return c->lifetime.reserved; }
static inline void gravity_aot_lifetime_destroy(gravity_aot_context *c) { gl_destroy(&c->lifetime); }

static inline gl_node *gravity_aot_resolve(gravity_aot_context *c,gravity_aot_value v) {
    if (c->error) return NULL;
    gl_node *node=gl_resolve(&c->lifetime,(uint64_t)v.integer);
    if (!node) gravity_aot_lifetime_error(c);
    return node;
}
static inline gravity_aot_value gravity_aot_token(uint64_t identity) {
    gravity_aot_value v=gravity_aot_int((int64_t)identity);
    v.kind=GRAVITY_AOT_REGION;
    return v;
}
static inline int gravity_aot_pack(gravity_lifetime *owner,gravity_aot_value v,gl_value *out) {
    out->padding=0;
    switch (v.kind) {
        case GRAVITY_AOT_NULL: out->kind=GL_NULL; out->integer=0; break;
        case GRAVITY_AOT_INT: out->kind=GL_INT; out->integer=v.integer; break;
        case GRAVITY_AOT_BOOL: out->kind=GL_BOOL; out->integer=v.integer; break;
        case GRAVITY_AOT_FLOAT: out->kind=GL_FLOAT; out->floating=v.floating; break;
        case GRAVITY_AOT_REGION: out->kind=GL_REFERENCE; out->handle=(uint64_t)v.integer; break;
        default: return gl_fail(owner,GL_INCOMPATIBLE,0);
    }
    return 1;
}
static inline gravity_aot_value gravity_aot_unpack(gl_value v) {
    switch (v.kind) {
        case GL_INT: return gravity_aot_int(v.integer);
        case GL_BOOL: return gravity_aot_bool((int)v.integer);
        case GL_FLOAT: return gravity_aot_float(v.floating);
        case GL_REFERENCE: return gravity_aot_token(v.handle);
        default: return gravity_aot_null();
    }
}

static inline gravity_aot_value gravity_aot_lifetime_new(gravity_aot_context *c,int record,
        const gravity_aot_value *args,uint32_t argc,gl_value *items) {
    gravity_lifetime *owner=&c->lifetime;
    uint32_t first=record?2:1;
    if (c->error) return gravity_aot_null();
    if (argc<first || argc-first>255 || !args || args[0].kind!=GRAVITY_AOT_INT ||
        (record && (args[1].kind!=GRAVITY_AOT_STRING || !args[1].string))) {
        gravity_aot_error(c,GRAVITY_AOT_TYPE);
        return gravity_aot_null();
    }
    for (uint32_t i=first;i<argc;++i) {
        if (!gravity_aot_pack(owner,args[i],&items[i-first])) {
            gravity_aot_lifetime_error(c);
            return gravity_aot_null();
        }
    }
    /* The emitter requires a static C string for the record layout. */
    gl_node *node=gl_new_data(owner,(uint32_t)args[0].integer,record?args[1].string:NULL,
                              record?args[1].length:0,items,argc-first,1);
    if (node) return gravity_aot_token(node->identity);
    gravity_aot_lifetime_error(c);
    return gravity_aot_null();
}
enum { GA_SLOT_HAS, GA_SLOT_GET, GA_SLOT_SET };
static inline gravity_aot_value gravity_aot_lifetime_slot(gravity_aot_context *c,int op,
        const gravity_aot_value *args,uint32_t argc) {
    gravity_lifetime *owner=&c->lifetime;
    if (c->error) return gravity_aot_null();
    if (argc!=(op==GA_SLOT_SET?4u:3u) || !args || args[0].kind!=GRAVITY_AOT_INT ||
        args[1].kind!=GRAVITY_AOT_INT || (args[2].kind!=GRAVITY_AOT_NULL &&
        (args[2].kind!=GRAVITY_AOT_OBJECT || !args[2].object))) {
        gravity_aot_error(c,GRAVITY_AOT_TYPE);
        return gravity_aot_null();
    }
    uint32_t scope=(uint32_t)args[0].integer, key=(uint32_t)args[1].integer;
    uintptr_t instance=args[2].kind==GRAVITY_AOT_NULL?0:(uintptr_t)args[2].object;
    if (op==GA_SLOT_SET) {
        if (args[3].kind==GRAVITY_AOT_REGION && gl_store(owner,scope,key,instance,(uint64_t)args[3].integer))
            return args[3];
    } else {
        gl_slot *slot=op==GA_SLOT_HAS ? gl_lookup_or_begin(owner,scope,key,instance) : gl_lookup(owner,scope,key,instance);
        if (!owner->error && op==GA_SLOT_HAS) return gravity_aot_bool(slot!=NULL);
        if (!owner->error && slot && gl_resolve(owner,slot->token)) return gravity_aot_token(slot->token);
    }
    gravity_aot_lifetime_error(c);
    return gravity_aot_null();
}
static inline gravity_aot_value gravity_aot_lifetime_read(gravity_aot_context *c,gravity_aot_value receiver,
        const char *name,int64_t index) {
    gl_node *node=gravity_aot_resolve(c,receiver);
    if (!node) return gravity_aot_null();
    if (name && !node->layout && !gravity_aot_text_compare(name,"count")) return gravity_aot_int(node->count);
    gl_value item;
    if (name) index=gl_field(node,name);
    if (gl_read(&c->lifetime,node,index,&item)) return gravity_aot_unpack(item);
    gravity_aot_lifetime_error(c);
    return gravity_aot_null();
}
static inline int gravity_aot_lifetime_write(gravity_aot_context *c,gravity_aot_value receiver,
        const char *name,int64_t index,gravity_aot_value value) {
    gl_node *node=gravity_aot_resolve(c,receiver);
    if (!node) return 0;
    if (name) index=gl_field(node,name);
    gl_value item;
    if (gravity_aot_pack(&c->lifetime,value,&item) && gl_write(&c->lifetime,node,index,item)) return 1;
    gravity_aot_lifetime_error(c);
    return 0;
}
static inline gravity_aot_value gravity_aot_lifetime_method(gravity_aot_context *c,gravity_aot_value receiver,
        const char *name,const gravity_aot_value *args,uint32_t count) {
    gl_node *node=gravity_aot_resolve(c,receiver);
    if (!node) return gravity_aot_null();
    gl_value item;
    if (count==1 && !gravity_aot_text_compare(name,"push")) {
        if (gravity_aot_pack(&c->lifetime,args[0],&item) && gl_push(&c->lifetime,node,item))
            return gravity_aot_int(node->count);
    } else if (count==0 && !gravity_aot_text_compare(name,"pop")) {
        if (gl_pop(&c->lifetime,node,&item)) return gravity_aot_unpack(item);
    } else gravity_aot_error(c,GRAVITY_AOT_METHOD);
    gravity_aot_lifetime_error(c);
    return gravity_aot_null();
}
#endif
