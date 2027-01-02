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
    ADA_EXTENSION_ABI_V2 = 2,
    ADA_EXTENSION_TARGET_LINUX_X64 = 1,
    ADA_EXTENSION_TARGET_ANDROID_ARM64 = 2,
    ADA_EXTENSION_RUN_EXPORTED = 0,
    ADA_EXTENSION_RUN_WINDOW_PLAY = 1,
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
#if !defined(ADA_EXTENSION_BUILD_V2)
ADA_EXTENSION_EXPORT int32_t ada_plugin_init_v1(AdaExtensionV1 *extension);
#endif

typedef struct AdaExtensionIntegerV2 {
    const char *key;
    int64_t value;
} AdaExtensionIntegerV2;

/* Read-only and borrowed until the initializer returns. Strings are UTF-8.
 * runtime_paths lists absolute paths to the private dependency binaries. */
typedef struct AdaExtensionHostV2 {
    uint32_t struct_size;
    uint32_t run_mode;
    const AdaExtensionIntegerV2 *integers;
    uint32_t integer_count;
    const char *const *runtime_paths;
    uint32_t runtime_path_count;
} AdaExtensionHostV2;

typedef int32_t (*AdaExtensionInitV2)(const AdaExtensionHostV2 *host, AdaExtensionV1 *extension);
#if defined(ADA_EXTENSION_BUILD_V2)
ADA_EXTENSION_EXPORT int32_t ada_plugin_init_v2(const AdaExtensionHostV2 *host, AdaExtensionV1 *extension);
#endif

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

int ada_extension_validate_elf(const uint8_t *bytes, size_t size, uint32_t target, uint32_t entry_abi,
                               const char *private_names, const char *filename);
int ada_extension_validate_pe(const uint8_t *bytes, size_t length, uint32_t entry_abi);
int ada_extension_validate_imports(const uint8_t *bytes, size_t length, const char *private_names);
void *ada_extension_pin(const uint16_t *absolute_path, const uint8_t *expected, size_t length);
void ada_extension_unpin(void *file);
int ada_extension_load_dependency(const uint16_t *absolute_path);
AdaLoadedExtension *ada_extension_open(
    const uint16_t *absolute_path, const char *package_id,
    uint32_t api_revision, uint32_t abi, const AdaExtensionHostV2 *host, int32_t *failure
);
void *ada_extension_pin_posix(const char *absolute_path, const uint8_t *expected, size_t length);
void ada_extension_unpin_posix(void *pin);
int ada_extension_load_dependency_posix(const char *absolute_path, void *pin);
AdaLoadedExtension *ada_extension_open_posix(
    const char *absolute_path, void *pin, const char *package_id, uint32_t api_revision,
    uint32_t abi, const AdaExtensionHostV2 *host, int32_t *failure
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
