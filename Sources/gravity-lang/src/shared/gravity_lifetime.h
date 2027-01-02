#ifndef GRAVITY_LIFETIME_H
#define GRAVITY_LIFETIME_H

/* Bounded, host-owned data regions shared by the VM and freestanding AOT.
 * Values have no GC or host pointers. An identity is an installation serial
 * and a byte offset. Resolve the serial before inspecting any retained page. */
#include <stdint.h>
#include <stddef.h>

#define GRAVITY_LIFETIME_ABI 1u
#define GRAVITY_LIFETIME_DEFAULT_LIMIT (64u * 1024u * 1024u)

enum { GL_FRAME=1, GL_SCENE=2 };
enum { GL_NULL, GL_INT, GL_BOOL, GL_FLOAT, GL_REFERENCE };
enum { GL_OK, GL_UNAVAILABLE, GL_EXPIRED, GL_BUDGET, GL_INCOMPATIBLE, GL_BOUNDS, GL_OVERFLOW, GL_INTERRUPTED };

typedef struct {
    union { int64_t integer; double floating; uint64_t handle; };
    uint32_t kind, padding;
} gl_value;

typedef struct gl_page {
    struct gl_page *next;
    uint32_t first, capacity, used;
#if UINTPTR_MAX > UINT32_MAX
    uint32_t padding;
#endif
} gl_page;

typedef struct {
    uint64_t identity;
    gl_value *items;
    const char *layout;
    uint32_t count, capacity;
} gl_node;

typedef struct gl_slot {
    struct gl_slot *next;
    uintptr_t instance;
    uint64_t token;
    uint32_t key;
} gl_slot;

typedef struct {
    gl_page *first, *current;
    gl_slot *slots;
    uint32_t generation, roots;
    size_t live, peak;
    uint64_t retirements;
} gl_region;

// A slot initializer is self-contained and cannot call user code. No nested
// initialization is legal, so a single checkpoint covers every inner literal.
typedef struct {
    gl_page *page;
    size_t live;
    uintptr_t instance;
    uint32_t scope, key, used;
} gl_initializer;

typedef struct {
    gl_region frame, scene;
    gl_initializer initializing;
    size_t limit, reserved, peak, requested, remaining;
    uint64_t requests, bytes;
    uint32_t error, scope;
    void *user;
    void *(*allocate)(void *,size_t);
    void (*release)(void *,void *,size_t);
    const char *site;  /* optional static diagnostic from generated code */
} gravity_lifetime;

/* One sequence per linked image. Shared libraries expose no regional values.
 * Never wrap and accidentally authorize an old token in a later world. */
#if defined(_MSC_VER)
__declspec(selectany) uint32_t gravity_lifetime_serial = 0;
#else
__attribute__((weak)) uint32_t gravity_lifetime_serial = 0;
#endif

#if defined(_MSC_VER) && !defined(__clang__)
#include <intrin.h>
#endif

static inline uint32_t gl_generation(void) {
#if defined(_MSC_VER) && !defined(__clang__)
    volatile long *counter=(volatile long *)&gravity_lifetime_serial;
    uint32_t previous=(uint32_t)_InterlockedCompareExchange(counter,0,0);
    while (previous!=UINT32_MAX) {
        uint32_t seen=(uint32_t)_InterlockedCompareExchange(counter,(long)(previous+1),(long)previous);
        if (previous==seen) return previous+1;
        previous=seen;
    }
#else
    uint32_t previous=__atomic_load_n(&gravity_lifetime_serial,__ATOMIC_RELAXED);
    while (previous!=UINT32_MAX) {
        if (__atomic_compare_exchange_n(&gravity_lifetime_serial,&previous,previous+1,0,
                                        __ATOMIC_RELAXED,__ATOMIC_RELAXED)) return previous+1;
    }
#endif
    return 0;
}

static inline gl_region *gl_domain(gravity_lifetime *owner,uint32_t scope) {
    return scope==GL_FRAME ? &owner->frame : scope==GL_SCENE ? &owner->scene : NULL;
}
static inline size_t gl_live(const gravity_lifetime *owner) {
    return owner->frame.live+owner->scene.live;
}
static inline void gl_abort_initializer(gravity_lifetime *owner) {
    gl_initializer *mark=&owner->initializing;
    if (!mark->scope) return;
    gl_region *region=gl_domain(owner,mark->scope);
    mark->scope=0;
    if (!region || !region->generation) return;
    region->current=mark->page ? mark->page : region->first;
    region->live=mark->live;
    for (gl_page *p=region->current;p;p=p->next) p->used=p==mark->page ? mark->used : 0;
}
static inline void gl_clear_error(gravity_lifetime *owner) {
    gl_abort_initializer(owner);
    owner->error=GL_OK;
    owner->site=NULL;
    owner->scope=0;
    owner->remaining=owner->requested=0;
}
static inline int gl_fail(gravity_lifetime *owner,uint32_t error,uint32_t scope) {
    gl_abort_initializer(owner);
    if (!owner->error) { owner->error=error; owner->scope=scope; }
    return 0;
}
static inline gl_region *gl_active(gravity_lifetime *owner,uint32_t scope) {
    gl_region *region=gl_domain(owner,scope);
    if (!region || !region->generation) { gl_fail(owner,GL_UNAVAILABLE,scope); return NULL; }
    return region;
}
static inline int gl_begin(gravity_lifetime *owner,uint32_t scope) {
    gl_region *region=gl_domain(owner,scope);
    gl_clear_error(owner);
    if (!region || region->generation) return gl_fail(owner,GL_INCOMPATIBLE,scope);
    if (!owner->limit) owner->limit=GRAVITY_LIFETIME_DEFAULT_LIMIT;
    region->generation=gl_generation();
    if (!region->generation) return gl_fail(owner,GL_OVERFLOW,scope);
    region->current=region->first;
    return 1;
}
static inline void gl_end(gravity_lifetime *owner,uint32_t scope) {
    gl_region *region=gl_domain(owner,scope);
    if (!region || !region->generation) return;
    if (owner->initializing.scope==scope) owner->initializing.scope=0;
    region->generation=0;
    region->slots=NULL;
    region->roots=0;
    region->live=0;
    region->current=NULL;
    ++region->retirements;
    for (gl_page *p=region->first;p;p=p->next) p->used=0;
}
static inline void gl_destroy(gravity_lifetime *owner) {
    for (uint32_t scope=GL_FRAME;scope<=GL_SCENE;++scope) {
        gl_end(owner,scope);
        gl_region *region=gl_domain(owner,scope);
        gl_page *p=region->first;
        while (p) {
            gl_page *next=p->next;
            if (owner->release) owner->release(owner->user,p,sizeof(gl_page)+p->capacity);
            p=next;
        }
        region->first=NULL;
    }
    owner->reserved=0;
}

static inline void *gl_allocate(gravity_lifetime *owner,uint32_t scope,size_t bytes,uint64_t *identity) {
    gl_region *region=gl_active(owner,scope);
    if (!region) return NULL;
    if (owner->error) return NULL;
    if (!bytes || bytes>UINT32_MAX-7u || bytes>SIZE_MAX-7u) { gl_fail(owner,GL_OVERFLOW,scope); return NULL; }
    size_t size=(bytes+7u)&~(size_t)7u;
    gl_page *prev=NULL, *page=region->current;
    while (page && size>page->capacity-page->used) { prev=page; page=page->next; }
    if (!page) {
        size_t remaining=owner->limit>owner->reserved ? owner->limit-owner->reserved : 0;
        size_t payload=remaining>sizeof(gl_page) ? (remaining-sizeof(gl_page))&~(size_t)7 : 0;
        uint32_t first=prev ? prev->first+prev->capacity : 0;
        size_t capacity=prev ? (prev->capacity<524288u ? 2u*prev->capacity : 1048576u) : 4096u;
        if (capacity<size) capacity=size;
        if (capacity>payload) capacity=payload;
        if (capacity>UINT32_MAX-first) capacity=(UINT32_MAX-first)&~(size_t)7;
        if (capacity<size || !owner->allocate ||
            !(page=(gl_page *)owner->allocate(owner->user,sizeof(gl_page)+capacity))) {
            owner->requested=size>SIZE_MAX-sizeof(gl_page) ? SIZE_MAX : size+sizeof(gl_page);
            owner->remaining=remaining;
            gl_fail(owner,GL_BUDGET,scope);
            return NULL;
        }
        page->first=first; page->capacity=(uint32_t)capacity; page->used=0; page->next=NULL;
        if (prev) prev->next=page; else region->first=page;
        owner->reserved+=sizeof(gl_page)+capacity;
    }
    region->current=page;
    unsigned char *result=(unsigned char *)(page+1)+page->used;
    if (identity) *identity=((uint64_t)region->generation<<32) | (page->first+page->used+1u);
    page->used+=(uint32_t)size;
    region->live+=size;
    if (region->peak<region->live) region->peak=region->live;
    if (owner->peak<gl_live(owner)) owner->peak=gl_live(owner);
    owner->bytes+=size;
    ++owner->requests;
    return result;
}

static inline uint32_t gl_scope(const gravity_lifetime *owner,uint64_t identity) {
    uint32_t generation=(uint32_t)(identity>>32);
    if (generation && generation==owner->frame.generation) return GL_FRAME;
    if (generation && generation==owner->scene.generation) return GL_SCENE;
    return 0;
}
static inline gl_node *gl_resolve(gravity_lifetime *owner,uint64_t identity) {
    uint32_t scope=gl_scope(owner,identity);
    gl_region *region=gl_domain(owner,scope);
    if (!region || !region->current) { gl_fail(owner,GL_EXPIRED,scope); return NULL; }
    uint32_t offset=(uint32_t)identity-1u;
    gl_page *page=region->current;
    if (offset<page->first) {
        page=region->first;
        while (page && offset>=page->first+page->capacity) page=page->next;
    }
    if (page && !(offset&7) && offset>=page->first && offset-page->first<=page->used &&
        page->used-(offset-page->first)>=sizeof(gl_node)) {
        gl_node *node=(gl_node *)((unsigned char *)(page+1)+(offset-page->first));
        if (node->identity==identity) return node;
    }
    gl_fail(owner,GL_EXPIRED,scope);
    return NULL;
}

static inline int gl_compatible(gravity_lifetime *owner,uint32_t scope,gl_value value) {
    if (value.kind<=GL_FLOAT) return 1;
    if (value.kind==GL_REFERENCE && gl_scope(owner,value.handle)==scope && gl_resolve(owner,value.handle)) return 1;
    return gl_fail(owner,GL_INCOMPATIBLE,scope);
}

static inline gl_node *gl_new_data(gravity_lifetime *owner,uint32_t scope,const char *layout,
                              size_t length,const gl_value *items,uint32_t count,int static_layout) {
    gl_region *region=gl_active(owner,scope);
    if (!region) return NULL;
    if ((count && !items) || (layout && !length) || length>SIZE_MAX-sizeof(gl_node)-1u ||
        count>(SIZE_MAX-sizeof(gl_node)-length-1u)/sizeof(gl_value)) {
        gl_fail(owner,GL_OVERFLOW,scope);
        return NULL;
    }
    for (uint32_t i=0;i<count;++i) if (!gl_compatible(owner,scope,items[i])) return NULL;
    size_t bytes=sizeof(gl_node)+sizeof(gl_value)*count+(layout && !static_layout?length+1u:0);
    uint64_t identity=0;
    gl_node *node=(gl_node *)gl_allocate(owner,scope,bytes,&identity);
    if (!node) return NULL;
    node->identity=identity;
    node->count=node->capacity=count;
    node->items=(gl_value *)(node+1);
    node->layout=layout;
    for (uint32_t i=0;i<count;++i) node->items[i]=items[i];
    /* A VM string may be collected. Only the native emitter supplies a module
     * literal whose address remains valid for the entire region. */
    if (layout && !static_layout) {
        char *copy=(char *)(node->items+count);
        for (size_t i=0;i<length;++i) copy[i]=layout[i];
        copy[length]=0;
        node->layout=copy;
    }
    return node;
}
static inline gl_node *gl_new(gravity_lifetime *owner,uint32_t scope,const char *layout,
                              size_t length,const gl_value *items,uint32_t count) {
    return gl_new_data(owner,scope,layout,length,items,count,0);
}
static inline int gl_name_equal(const char *segment,const char *name) {
    if (!segment || !name) return 0;
    while (*segment && *segment!='|' && *name==*segment) { ++segment; ++name; }
    return !*name && (!*segment || *segment=='|');
}
static inline int gl_field(const gl_node *node,const char *key) {
    const char *field=node->layout;
    if (!field) return -1;
    for (uint32_t i=0;i<node->count;++i) {
        while (*field && *field!='|') ++field;
        if (!*field) return -1;
        if (gl_name_equal(++field,key)) return (int)i;
    }
    return -1;
}
static inline int gl_read(gravity_lifetime *owner,gl_node *node,int64_t index,gl_value *value) {
    if (!node) return 0;
    if (index<0 || (uint64_t)index>=node->count) return gl_fail(owner,GL_BOUNDS,gl_scope(owner,node->identity));
    *value=node->items[index];
    return 1;
}
static inline int gl_write(gravity_lifetime *owner,gl_node *node,int64_t index,gl_value value) {
    if (!node) return 0;
    uint32_t scope=gl_scope(owner,node->identity);
    if (index<0 || (uint64_t)index>=node->count) return gl_fail(owner,GL_BOUNDS,scope);
    if (!gl_compatible(owner,scope,value)) return 0;
    node->items[index]=value;
    return 1;
}
static inline int gl_push(gravity_lifetime *owner,gl_node *node,gl_value value) {
    if (!node) return 0;
    uint32_t scope=gl_scope(owner,node->identity);
    if (node->layout) return gl_fail(owner,GL_INCOMPATIBLE,scope);
    if (!gl_compatible(owner,scope,value)) return 0;
    if (node->capacity==node->count) {
        if (node->count>UINT32_MAX/2u || (size_t)node->count>(SIZE_MAX/sizeof(gl_value))/2u)
            return gl_fail(owner,GL_OVERFLOW,scope);
        uint32_t capacity=node->count ? 2*node->count : 4;
        gl_value *next=(gl_value *)gl_allocate(owner,scope,capacity*sizeof(gl_value),NULL);
        if (!next) return 0;
        for (uint32_t i=0;i<node->count;++i) next[i]=node->items[i];
        node->items=next;
        node->capacity=capacity;
    }
    node->items[node->count++]=value;
    return 1;
}
static inline int gl_pop(gravity_lifetime *owner,gl_node *node,gl_value *value) {
    if (!node) return 0;
    if (node->layout || !node->count) return gl_fail(owner,GL_BOUNDS,gl_scope(owner,node->identity));
    *value=node->items[--node->count];
    return 1;
}
static inline gl_slot *gl_lookup(gravity_lifetime *owner,uint32_t scope,uint32_t key,uintptr_t instance) {
    gl_region *region=gl_active(owner,scope);
    if (!region) return NULL;
    for (gl_slot *slot=region->slots;slot;slot=slot->next) {
        if (slot->key==key && slot->instance==instance) return slot;
    }
    return NULL;
}
static inline gl_slot *gl_lookup_or_begin(gravity_lifetime *owner,uint32_t scope,uint32_t key,uintptr_t instance) {
    gl_slot *slot=gl_lookup(owner,scope,key,instance);
    if (owner->error || slot) return slot;
    if (!key || owner->initializing.scope) {
        gl_fail(owner,GL_INCOMPATIBLE,scope);
        return NULL;
    }
    gl_region *region=gl_domain(owner,scope);
    owner->initializing=(gl_initializer){region->current,region->live,instance,scope,key,
                                         region->current ? region->current->used : 0};
    return NULL;
}
static inline int gl_store(gravity_lifetime *owner,uint32_t scope,uint32_t key,uintptr_t instance,uint64_t token) {
    gl_initializer *mark=&owner->initializing;
    if (mark->scope && (mark->scope!=scope || mark->key!=key || mark->instance!=instance))
        return gl_fail(owner,GL_INCOMPATIBLE,scope);
    if (!key || !scope || gl_scope(owner,token)!=scope || !gl_resolve(owner,token))
        return gl_fail(owner,GL_INCOMPATIBLE,scope);
    gl_slot *slot=gl_lookup(owner,scope,key,instance);
    if (!slot) {
        gl_region *region=gl_domain(owner,scope);
        if (!region || owner->error) return 0;
        slot=(gl_slot *)gl_allocate(owner,scope,sizeof(gl_slot),NULL);
        if (!slot) return 0;
        slot->key=key;
        slot->instance=instance;
        slot->next=region->slots;
        region->slots=slot;
        ++region->roots;
    }
    slot->token=token;
    mark->scope=0;
    return 1;
}
static inline void gl_drop_instance(gravity_lifetime *owner,uintptr_t instance) {
    if (!instance) return;
    for (uint32_t scope=GL_FRAME;scope<=GL_SCENE;++scope) {
        gl_region *region=gl_domain(owner,scope);
        gl_slot **link=&region->slots;
        while (*link) {
            gl_slot *slot=*link;
            if (slot->instance==instance) { *link=slot->next; --region->roots; }
            else link=&slot->next;
        }
    }
}
#endif
