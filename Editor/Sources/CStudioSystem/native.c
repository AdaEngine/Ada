#if defined(__linux__) || defined(_WIN32)
#define _GNU_SOURCE
#include "CStudioSystem.h"
#include <stdlib.h>
#include <string.h>

typedef const AdaStudioAdapter *(*entry_point)(void);

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
typedef HMODULE image;

static image open_image(const char *path) {
    int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
    if (length < 4 || length > 32767) return NULL;
    WCHAR *wide = malloc((size_t)length * sizeof(WCHAR));
    if (!wide) return NULL;
    image result = NULL;
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, length)) {
        for (int i = 0; i < length; ++i) if (wide[i] == '/') wide[i] = '\\';
        if (wide[1] == ':' && wide[2] == '\\') {
            result = LoadLibraryExW(wide, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
        }
    }
    free(wide);
    return result;
}

static entry_point entry(image module) {
    FARPROC pointer = GetProcAddress(module, "ada_studio_v1");
    HMODULE owner = NULL;
    DWORD flags = GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT;
    if (!pointer || !GetModuleHandleExW(flags, (LPCWSTR)pointer, &owner) || module != owner) return NULL;
    return (entry_point)pointer;
}

#define unload FreeLibrary
#else
#include <dlfcn.h>
#include <link.h>
#include <sys/resource.h>
typedef void *image;

static image open_image(const char *path) {
    if (*path != '/') return NULL;
    return dlopen(path, RTLD_LOCAL | RTLD_NOW);
}

static entry_point entry(image module) {
    void *pointer = dlsym(module, "ada_studio_v1");
    struct link_map *map = NULL;
    Dl_info info;
    if (!pointer || dlinfo(module, RTLD_DI_LINKMAP, &map) || !map ||
        !dladdr(pointer, &info) || (uintptr_t)info.dli_fbase != map->l_addr) return NULL;
    return (entry_point)pointer;
}

#define unload dlclose
#endif

struct ada_library {
    image modules[17];
    uint32_t loaded;
    AdaStudioInvoke calls[64];
    uint32_t count;
    const AdaStudioFunction *table;
    uint32_t checked;
};

ada_library *ada_library_create(void) {
#ifdef _WIN32
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    if (!SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32)) return NULL;
#else
    struct rlimit zero = {0, 0};
    setrlimit(RLIMIT_CORE, &zero);
#endif
    return calloc(1, sizeof(ada_library));
}

int ada_library_load(ada_library *library, const char *path, uint32_t expected_functions) {
    if (!library || !path || library->loaded >= 17 || expected_functions > 64 || library->table) return 0;
    image module = open_image(path);
    if (!module) return 0;
    library->modules[library->loaded++] = module;
    if (!expected_functions) return 1;
    entry_point get = entry(module);
    if (!get) return 0;
    const AdaStudioAdapter *api = get();
    if (!api || api->version != 1 || api->count != expected_functions || !api->functions) return 0;
    library->count = api->count;
    library->table = api->functions;
    return 1;
}

int ada_library_match(ada_library *library, uint32_t index, const char *id, const char *signature) {
    if (!library || !id || !signature || index >= library->count || index != library->checked) return 0;
    const AdaStudioFunction *function = &library->table[index];
    if (!function->name || !function->signature || !function->invoke ||
        strcmp(function->name, id) || strcmp(function->signature, signature)) return 0;
    library->calls[index] = function->invoke;
    library->checked++;
    return 1;
}

int ada_library_invoke(ada_library *library, uint32_t index, const AdaStudioValue *inputs, uint32_t count, AdaStudioValue *output) {
    if (!library || !output || index >= library->count || library->checked != library->count ||
        count > 16 || (!inputs && count)) return 0;
    memset(output, 0, sizeof(*output));
    return library->calls[index](inputs, count, output) == 0;
}

void ada_library_close(ada_library *library) {
    if (!library) return;
    while (library->loaded) unload(library->modules[--library->loaded]);
    free(library);
}
#endif
