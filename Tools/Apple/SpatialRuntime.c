#include "SpatialRuntime.h"
#include "shared/gravity_macros.h"
#include "compiler/gravity_compiler.h"
#include "runtime/gravity_core.h"
#include "runtime/gravity_vm.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct SpatialRuntime {
    gravity_delegate_t delegate;
    gravity_vm *vm;
    gravity_closure_t *frame;
    gravity_value_t result;
    char error[512];
};

static void report(gravity_vm *vm, error_type_t type, const char *description, error_desc_t location, void *data) {
    SpatialRuntime *game = data;
    if (type == GRAVITY_WARNING || game->error[0]) return;
    snprintf(game->error, sizeof game->error, "SpatialRuntime.gravity:%d %s", location.lineno, description);
}

SpatialRuntime *spatial_create(const char *source, const char *entryPoint) {
    SpatialRuntime *game = calloc(1, sizeof *game);
    if (!game) return NULL;
    game->delegate.error_callback = report;
    game->delegate.xdata = game;
    game->vm = gravity_vm_new(&game->delegate);
    gravity_compiler_t *compiler = gravity_compiler_create(&game->delegate);
    gravity_closure_t *entry = gravity_compiler_run(compiler, source, strlen(source), 0, true, true);
    if (entry) {
        gravity_compiler_transfer(compiler, game->vm);
        if (gravity_vm_runmain(game->vm, entry)) {
            gravity_value_t fn = gravity_vm_getvalue(game->vm, entryPoint, (uint32_t)strlen(entryPoint));
            if (VALUE_ISA_CLOSURE(fn)) game->frame = VALUE_AS_CLOSURE(fn);
        }
    }
    gravity_compiler_free(compiler);
    if (!game->frame && !game->error[0]) strcpy(game->error, "Missing spatial frame entry point");
    return game;
}

int spatial_restore(SpatialRuntime *game, const char *function, const char *state) {
    if (!game || !game->frame || game->error[0]) return 0;
    gravity_value_t fn = gravity_vm_getvalue(game->vm, function, (uint32_t)strlen(function));
    if (!VALUE_ISA_CLOSURE(fn)) return 0;
    gravity_value_t line = VALUE_FROM_CSTRING(game->vm, state);
    if (!gravity_vm_runclosure(game->vm, VALUE_AS_CLOSURE(fn), VALUE_FROM_NULL, &line, 1)) return 0;
    gravity_value_t result = gravity_vm_result(game->vm);
    return VALUE_ISA_BOOL(result) && result.n;
}

const char *spatial_error(SpatialRuntime *game) {
    return game ? game->error : "Unable to allocate game";
}

SpatialRuntimeValue spatial_frame(SpatialRuntime *game, double dt, int action, double x, double z, double lift) {
    if (!game || !game->frame || game->error[0]) return NULL;
    gravity_value_t args[] = {VALUE_FROM_FLOAT(dt), VALUE_FROM_INT(action),
                              VALUE_FROM_FLOAT(x), VALUE_FROM_FLOAT(z), VALUE_FROM_FLOAT(lift)};
    if (!gravity_vm_runclosure(game->vm, game->frame, VALUE_FROM_NULL, args, 5)) return NULL;
    gravity_value_t result = gravity_vm_result(game->vm);
    if (VALUE_ISA_LIST(result)) {
        game->result = result;
        return &game->result;
    }
    strcpy(game->error, "Invalid frame");
    return NULL;
}

void spatial_free(SpatialRuntime *game) {
    if (!game) return;
    gravity_vm_free(game->vm);
    gravity_core_free();
    free(game);
}

int spatial_count(SpatialRuntimeValue v) {
    if (!v) return 0;
    gravity_value_t value = *(const gravity_value_t *)v;
    return VALUE_ISA_LIST(value) ? (int)LIST_COUNT(value) : 0;
}

SpatialRuntimeValue spatial_at(SpatialRuntimeValue v, int index) {
    if (index < 0 || index >= spatial_count(v)) return NULL;
    gravity_value_t value = *(const gravity_value_t *)v;
    return &LIST_VALUE_AT_INDEX(value, index);
}

const char *spatial_string(SpatialRuntimeValue v) {
    if (!v) return NULL;
    gravity_value_t value = *(const gravity_value_t *)v;
    return VALUE_ISA_STRING(value) ? VALUE_AS_CSTRING(value) : NULL;
}

double spatial_number(SpatialRuntimeValue v) {
    if (!v) return 0;
    gravity_value_t value = *(const gravity_value_t *)v;
    if (VALUE_ISA_FLOAT(value)) return VALUE_AS_FLOAT(value);
    if (VALUE_ISA_INT(value) || VALUE_ISA_BOOL(value)) return VALUE_AS_INT(value);
    return 0;
}
