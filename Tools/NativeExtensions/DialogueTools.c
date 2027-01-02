#define ADA_EXTENSION_BUILD 1
#include "AdaNativeExtension.h"
#include <stdio.h>
#include <string.h>

static int32_t invoke(
    void *context, const char *method, const AdaExtensionValueV1 *args,
    uint32_t count, AdaExtensionValueV1 *result, uint8_t *buffer, uint32_t capacity
) {
    (void)context;
    const char prefix[] = "Hello, ";
    const size_t prefix_size = sizeof(prefix) - 1;
    if (strcmp(method, "value") || count != 1 || args[0].type != ADA_EXTENSION_STRING ||
        capacity < prefix_size || args[0].byte_count > capacity - prefix_size) {
        return 1;
    }
    memcpy(buffer, prefix, prefix_size);
    memcpy(buffer + prefix_size, args[0].bytes, args[0].byte_count);
    result->type = ADA_EXTENSION_STRING;
    result->byte_count = (uint32_t)prefix_size + args[0].byte_count;
    return 0;
}

static void shutdown(void *context) {
    (void)context;
    fputs("Dialogue Tools stopped\n", stderr);
}

int32_t ada_plugin_init_v1(AdaExtensionV1 *extension) {
    if (extension->struct_size < sizeof(*extension)) {
        return 1;
    }
    *extension = (AdaExtensionV1){
        .struct_size = sizeof(*extension), .abi_version = ADA_EXTENSION_ABI_V1,
        .package_id = "example.dialogue-tools", .api_revision = 1,
        .invoke = invoke, .shutdown = shutdown
    };
    fputs("Dialogue Tools started\n", stderr);
    return 0;
}
