#ifndef ADA_EXTENSION_SESSION_H
#define ADA_EXTENSION_SESSION_H

struct AdaLoadedExtension {
    AdaExtensionV1 table;
};

static AdaLoadedExtension *initialize_session(
    AdaExtensionInitV1 initialize_v1, AdaExtensionInitV2 initialize_v2,
    const char *package_id, uint32_t api_revision, uint32_t abi, const AdaExtensionHostV2 *host, int32_t *failure
) {
    if ((!initialize_v1 && !initialize_v2) || (initialize_v2 && !host)) {
        *failure = ADA_EXTENSION_LOAD_SYMBOL;
        return NULL;
    }
    AdaLoadedExtension *loaded = calloc(1, sizeof(*loaded));
    if (!loaded) {
        *failure = ADA_EXTENSION_LOAD_INITIALIZE;
        return NULL;
    }
    AdaExtensionV1 *table = &loaded->table;
    table->struct_size = sizeof(*table);
    int32_t status = abi == ADA_EXTENSION_ABI_V1
        ? initialize_v1(table) : initialize_v2(host, table);
    if (status != 0) {
        *failure = ADA_EXTENSION_LOAD_INITIALIZE;
        free(loaded);
        return NULL;
    }
    if (table->abi_version != abi || table->struct_size < offsetof(AdaExtensionV1, tick) ||
        !table->shutdown || !table->invoke || !table->package_id ||
        strcmp(table->package_id, package_id) || table->api_revision != api_revision) {
        *failure = ADA_EXTENSION_LOAD_IDENTITY;
        if (table->abi_version == abi &&
            table->struct_size >= offsetof(AdaExtensionV1, tick) && table->shutdown) {
            table->shutdown(table->context);
        }
        free(loaded);
        return NULL;
    }
    if (table->struct_size < sizeof(*table)) {
        table->tick = NULL;
    }
    *failure = ADA_EXTENSION_LOAD_SUCCESS;
    return loaded;
}

int32_t ada_extension_invoke(
    AdaLoadedExtension *extension, const char *method, const AdaExtensionValueV1 *arguments,
    uint32_t count, AdaExtensionValueV1 *result, uint8_t *buffer, uint32_t capacity
) {
    return extension->table.invoke(extension->table.context, method, arguments, count, result, buffer, capacity);
}

void ada_extension_tick(AdaLoadedExtension *extension) {
    if (extension->table.tick) {
        extension->table.tick(extension->table.context);
    }
}

void ada_extension_close(AdaLoadedExtension *extension) {
    extension->table.shutdown(extension->table.context);
    free(extension);
}
#endif
