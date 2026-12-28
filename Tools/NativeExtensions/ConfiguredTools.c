#define ADA_EXTENSION_BUILD 1
#define ADA_EXTENSION_BUILD_V2 1
#include "AdaNativeExtension.h"
#include <stdlib.h>
#include <string.h>
#include <windows.h>

static int32_t invoke(void *context, const char *method, const AdaExtensionValueV1 *args,
                      uint32_t count, AdaExtensionValueV1 *result, uint8_t *buffer, uint32_t capacity) {
    (void)buffer;
    (void)capacity;
    const int64_t bonus = *(const int64_t *)context;
    if (strcmp(method, "value") || count != 1 || args[0].type != ADA_EXTENSION_INT || args[0].integer > INT64_MAX - bonus) {
        return 1;
    }
    *result = (AdaExtensionValueV1){.type = ADA_EXTENSION_INT, .integer = args[0].integer + bonus};
    return 0;
}

static void close_session(void *context) { free(context); }

int32_t ada_plugin_init_v2(const AdaExtensionHostV2 *host, AdaExtensionV1 *extension) {
    if (!host || host->struct_size < sizeof(*host) || extension->struct_size < sizeof(*extension) ||
        !host->integers || host->runtime_path_count != 1 || !host->runtime_paths[0] ||
        !GetModuleHandleW(L"score-support.dll")) {
        return 1;
    }
    int64_t value = 0;
    for (uint32_t index = 0; index < host->integer_count; ++index) {
        const AdaExtensionIntegerV2 *setting = &host->integers[index];
        if (strcmp(setting->key, "bonus") == 0) value = setting->value;
    }
    if (value < 1 || value > 100) return 1;
    int64_t *bonus = malloc(sizeof(*bonus));
    if (!bonus) return 1;
    *bonus = value;
    *extension = (AdaExtensionV1){
        .struct_size = sizeof(*extension), .abi_version = ADA_EXTENSION_ABI_V2,
        .package_id = "example.configured-tools", .api_revision = 1, .context = bonus,
        .invoke = invoke, .shutdown = close_session
    };
    return 0;
}
