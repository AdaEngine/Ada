#define ADA_EXTENSION_BUILD 1
#include "AdaNativeExtension.h"
#include <stdio.h>
#include <string.h>

static int32_t invoke(
    void *context, const char *method, const AdaExtensionValueV1 *args,
    uint32_t count, AdaExtensionValueV1 *result, uint8_t *buffer, uint32_t capacity
) {
    (void)context;
    (void)buffer;
    (void)capacity;
    if (strcmp(method, "value") || count != 1 || args[0].type != ADA_EXTENSION_INT || args[0].integer > INT64_MAX - 10) {
        return 1;
    }
    result->type = ADA_EXTENSION_INT;
    result->integer = args[0].integer + 10;
    return 0;
}

static void shutdown(void *context) {
    (void)context;
    fputs("Score Tools stopped\n", stderr);
}

int32_t ada_plugin_init_v1(AdaExtensionV1 *extension) {
    if (extension->struct_size < sizeof(*extension)) {
        return 1;
    }
    *extension = (AdaExtensionV1){
        .struct_size = sizeof(*extension), .abi_version = ADA_EXTENSION_ABI_V1,
        .package_id = "example.score-tools", .api_revision = 1,
        .invoke = invoke, .shutdown = shutdown
    };
    fputs("Score Tools started\n", stderr);
    return 0;
}
