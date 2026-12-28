#ifndef ADA_NATIVE_EXTENSION_H
#define ADA_NATIVE_EXTENSION_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32) && defined(ADA_EXTENSION_BUILD)
#define ADA_EXTENSION_EXPORT __declspec(dllexport)
#else
#define ADA_EXTENSION_EXPORT
#endif

enum {
    ADA_EXTENSION_ABI_V1 = 1,
    ADA_EXTENSION_VOID = 0,
    ADA_EXTENSION_BOOL = 1,
    ADA_EXTENSION_INT = 2,
    ADA_EXTENSION_FLOAT = 3,
    ADA_EXTENSION_STRING = 4,
    ADA_EXTENSION_RESULT_LIMIT = 65536
};

typedef struct AdaExtensionValueV1 {
    uint32_t type;
    uint32_t byte_count;
    int64_t integer;
    double real;
    /* Input strings are borrowed for the call. Output strings use result_bytes. */
    const uint8_t *bytes;
} AdaExtensionValueV1;

typedef int32_t (*AdaExtensionInvokeV1)(
    void *context, const char *method, const AdaExtensionValueV1 *arguments,
    uint32_t argument_count, AdaExtensionValueV1 *result,
    uint8_t *result_bytes, uint32_t result_capacity
);
typedef void (*AdaExtensionLifecycleV1)(void *context);

typedef struct AdaExtensionV1 {
    uint32_t struct_size;
    uint32_t abi_version;
    const char *package_id;
    uint32_t api_revision;
    void *context;
    AdaExtensionInvokeV1 invoke;
    AdaExtensionLifecycleV1 shutdown;
    AdaExtensionLifecycleV1 tick;
} AdaExtensionV1;

/* The host zeroes the table and sets struct_size to its output capacity.
 * The extension sets struct_size to its table size and returns 0 on success.
 * On an initialization error the extension releases its own partial state.
 * package_id stays valid until shutdown. All callbacks are serialized. */
typedef int32_t (*AdaExtensionInitV1)(AdaExtensionV1 *extension);
ADA_EXTENSION_EXPORT int32_t ada_plugin_init_v1(AdaExtensionV1 *extension);

#ifndef ADA_EXTENSION_BUILD
typedef struct AdaLoadedExtension AdaLoadedExtension;

enum {
    ADA_EXTENSION_LOAD_SUCCESS = 0,
    ADA_EXTENSION_LOAD_LIBRARY = 1,
    ADA_EXTENSION_LOAD_SYMBOL = 2,
    ADA_EXTENSION_LOAD_INITIALIZE = 3,
    ADA_EXTENSION_LOAD_IDENTITY = 4,
    ADA_EXTENSION_LOAD_ALREADY_LOADED = 5
};

int ada_extension_validate_pe(const uint8_t *bytes, size_t length, int require_entry);
int ada_extension_validate_imports(const uint8_t *bytes, size_t length, const char *private_names);
void *ada_extension_pin(const uint16_t *absolute_path, const uint8_t *expected, size_t length);
void ada_extension_unpin(void *file);
int ada_extension_load_dependency(const uint16_t *absolute_path);
AdaLoadedExtension *ada_extension_open(
    const uint16_t *absolute_path, const char *package_id,
    uint32_t api_revision, int32_t *failure
);
int32_t ada_extension_invoke(
    AdaLoadedExtension *extension, const char *method, const AdaExtensionValueV1 *arguments,
    uint32_t count, AdaExtensionValueV1 *result, uint8_t *buffer, uint32_t capacity
);
void ada_extension_tick(AdaLoadedExtension *extension);
void ada_extension_close(AdaLoadedExtension *extension);
#endif

#ifdef __cplusplus
}
#endif

#endif
