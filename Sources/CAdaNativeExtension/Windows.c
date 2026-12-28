#include "AdaNativeExtension.h"

#if defined(_WIN64)
#include <windows.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

struct AdaLoadedExtension {
    AdaExtensionV1 table;
};

typedef struct AdaImage {
    IMAGE_NT_HEADERS64 nt;
    size_t sections;
    uint16_t count;
} AdaImage;

static int contains(size_t length, size_t offset, size_t count) {
    return offset <= length && count <= length - offset;
}

static size_t file_offset(
    const uint8_t *bytes, size_t length, size_t sections, uint16_t count,
    uint32_t rva, size_t size, int executable
) {
    for (uint16_t i = 0; i < count; ++i) {
        IMAGE_SECTION_HEADER section;
        memcpy(&section, bytes + sections + i * sizeof(section), sizeof(section));
        if (rva < section.VirtualAddress ||
            (executable && !(section.Characteristics & IMAGE_SCN_MEM_EXECUTE))) {
            continue;
        }
        size_t delta = rva - section.VirtualAddress;
        size_t offset = (size_t)section.PointerToRawData + delta;
        if (contains(section.SizeOfRawData, delta, size) && contains(length, offset, size)) {
            return offset;
        }
    }
    return SIZE_MAX;
}

static int inspect_image(const uint8_t *bytes, size_t length, AdaImage *image) {
    IMAGE_DOS_HEADER dos;
    IMAGE_NT_HEADERS64 nt;
    if (!bytes || length < sizeof(dos)) {
        return 0;
    }
    memcpy(&dos, bytes, sizeof(dos));
    if (dos.e_magic != IMAGE_DOS_SIGNATURE || dos.e_lfanew < (LONG)sizeof(dos) ||
        !contains(length, (size_t)dos.e_lfanew, sizeof(nt))) {
        return 0;
    }
    memcpy(&nt, bytes + dos.e_lfanew, sizeof(nt));
    if (nt.Signature != IMAGE_NT_SIGNATURE || nt.FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
        !(nt.FileHeader.Characteristics & IMAGE_FILE_DLL) || nt.OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
        nt.FileHeader.SizeOfOptionalHeader < sizeof(nt.OptionalHeader) ||
        !nt.FileHeader.NumberOfSections || nt.FileHeader.NumberOfSections > 96) {
        return 0;
    }
    image->sections = (size_t)dos.e_lfanew + offsetof(IMAGE_NT_HEADERS64, OptionalHeader) +
        nt.FileHeader.SizeOfOptionalHeader;
    image->count = nt.FileHeader.NumberOfSections;
    image->nt = nt;
    return contains(length, image->sections, image->count * sizeof(IMAGE_SECTION_HEADER));
}

int ada_extension_validate_pe(const uint8_t *bytes, size_t length, uint32_t entry_abi) {
    AdaImage image;
    if (!inspect_image(bytes, length, &image)) {
        return 0;
    }
    if (!entry_abi) {
        return 1;
    }
    IMAGE_DATA_DIRECTORY directory = image.nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
    IMAGE_EXPORT_DIRECTORY table;
    if (!image.nt.OptionalHeader.NumberOfRvaAndSizes || !directory.VirtualAddress || directory.Size < sizeof(table)) {
        return 0;
    }
    size_t sections = image.sections;
    uint16_t count = image.count;
    size_t exports = file_offset(bytes, length, sections, count, directory.VirtualAddress, sizeof(table), 0);
    if (exports == SIZE_MAX) {
        return 0;
    }
    memcpy(&table, bytes + exports, sizeof(table));
    size_t names = file_offset(bytes, length, sections, count, table.AddressOfNames, (size_t)table.NumberOfNames * sizeof(uint32_t), 0);
    size_t ordinals = file_offset(bytes, length, sections, count, table.AddressOfNameOrdinals, (size_t)table.NumberOfNames * sizeof(uint16_t), 0);
    size_t functions = file_offset(bytes, length, sections, count, table.AddressOfFunctions, (size_t)table.NumberOfFunctions * sizeof(uint32_t), 0);
    if (names == SIZE_MAX || ordinals == SIZE_MAX || functions == SIZE_MAX) {
        return 0;
    }
    if (entry_abi != ADA_EXTENSION_ABI_V1 && entry_abi != ADA_EXTENSION_ABI_V2) {
        return 0;
    }
    const char *entry = entry_abi == ADA_EXTENSION_ABI_V1 ? "ada_plugin_init_v1" : "ada_plugin_init_v2";
    const size_t entry_length = strlen(entry) + 1;
    for (uint32_t i = 0; i < table.NumberOfNames; ++i) {
        uint32_t name_rva;
        memcpy(&name_rva, bytes + names + i * sizeof(name_rva), sizeof(name_rva));
        size_t name = file_offset(bytes, length, sections, count, name_rva, entry_length, 0);
        if (name == SIZE_MAX || memcmp(bytes + name, entry, entry_length)) {
            continue;
        }
        uint16_t ordinal;
        memcpy(&ordinal, bytes + ordinals + i * sizeof(ordinal), sizeof(ordinal));
        if (ordinal >= table.NumberOfFunctions) {
            return 0;
        }
        uint32_t function;
        memcpy(&function, bytes + functions + ordinal * sizeof(function), sizeof(function));
        if (function >= directory.VirtualAddress && function - directory.VirtualAddress < directory.Size) {
            return 0;
        }
        return file_offset(bytes, length, sections, count, function, 1, 1) != SIZE_MAX;
    }
    return 0;
}

static int platform_library(const char *name) {
    if (_strnicmp(name, "api-ms-win-", 11) == 0 || _strnicmp(name, "ext-ms-win-", 11) == 0) {
        return 1;
    }
    wchar_t path[MAX_PATH];
    UINT directory_size = GetSystemDirectoryW(path, MAX_PATH);
    if (!directory_size || directory_size + 1 >= MAX_PATH) {
        return 0;
    }
    path[directory_size] = L'\\';
    wchar_t *basename = path + directory_size + 1;
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, name, -1, basename, (int)(MAX_PATH - directory_size - 1))) {
        return 0;
    }
    DWORD attributes = GetFileAttributesW(path);
    if (attributes == INVALID_FILE_ATTRIBUTES || (attributes & FILE_ATTRIBUTE_DIRECTORY)) {
        return 0;
    }
    HMODULE loaded = GetModuleHandleW(basename);
    if (loaded) {
        wchar_t existing[MAX_PATH];
        DWORD copied = GetModuleFileNameW(loaded, existing, MAX_PATH);
        return copied && copied < MAX_PATH && _wcsicmp(path, existing) == 0;
    }
    return 1;
}

static int allows_library(const char *name, const char *private_names) {
    size_t length = strlen(name);
    for (const char *entry = private_names; *entry;) {
        size_t count = strcspn(entry, "\n");
        if (count == length && _strnicmp(name, entry, length) == 0) {
            return 1;
        }
        entry += count + (entry[count] == '\n' ? 1 : 0);
    }
    return platform_library(name);
}

static int library_character(char value) {
    return (value >= 'a' && value <= 'z') || (value >= 'A' && value <= 'Z') ||
        (value >= '0' && value <= '9') || value == '_' || value == '-';
}

static int validate_forwarders(const uint8_t *bytes, size_t length, const AdaImage *image, const char *private_names) {
    if (!image->nt.OptionalHeader.NumberOfRvaAndSizes) {
        return 1;
    }
    IMAGE_DATA_DIRECTORY directory = image->nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
    if (!directory.VirtualAddress && !directory.Size) {
        return 1;
    }
    IMAGE_EXPORT_DIRECTORY table;
    size_t exports = file_offset(bytes, length, image->sections, image->count, directory.VirtualAddress, directory.Size, 0);
    if (exports == SIZE_MAX || directory.Size < sizeof(table)) {
        return 0;
    }
    memcpy(&table, bytes + exports, sizeof(table));
    if (!table.NumberOfFunctions) {
        return 1;
    }
    size_t functions = file_offset(bytes, length, image->sections, image->count, table.AddressOfFunctions,
        (size_t)table.NumberOfFunctions * sizeof(uint32_t), 0);
    if (functions == SIZE_MAX) {
        return 0;
    }
    for (uint32_t i = 0; i < table.NumberOfFunctions; ++i) {
        uint32_t target;
        memcpy(&target, bytes + functions + i * sizeof(target), sizeof(target));
        if (target < directory.VirtualAddress || target - directory.VirtualAddress >= directory.Size) {
            continue;
        }
        size_t delta = target - directory.VirtualAddress;
        const char *forwarder = (const char *)(bytes + exports + delta);
        const char *end = memchr(forwarder, 0, directory.Size - delta);
        const char *dot = end ? memchr(forwarder, '.', (size_t)(end - forwarder)) : NULL;
        char library[128];
        if (!dot || dot == forwarder || dot + 1 == end || (size_t)(dot - forwarder) >= sizeof(library) - sizeof(".dll")) {
            return 0;
        }
        size_t name_length = (size_t)(dot - forwarder);
        for (size_t index = 0; index < name_length; ++index) {
            if (!library_character(forwarder[index])) {
                return 0;
            }
        }
        memcpy(library, forwarder, name_length);
        memcpy(library + name_length, ".dll", sizeof(".dll"));
        if (!allows_library(library, private_names)) {
            return 0;
        }
    }
    return 1;
}

static int validate_import_table(
    const uint8_t *bytes, size_t length, const AdaImage *image,
    uint32_t directory_index, const char *private_names
) {
    if (image->nt.OptionalHeader.NumberOfRvaAndSizes <= directory_index) {
        return 1;
    }
    IMAGE_DATA_DIRECTORY table = image->nt.OptionalHeader.DataDirectory[directory_index];
    if (!table.VirtualAddress && !table.Size) {
        return 1;
    }
    int delayed = directory_index == IMAGE_DIRECTORY_ENTRY_DELAY_IMPORT;
    /* A delayed import descriptor has eight 32-bit fields, including its
       flags and name RVA. Ordinary imports use IMAGE_IMPORT_DESCRIPTOR. */
    size_t stride = delayed ? 8 * sizeof(uint32_t) : sizeof(IMAGE_IMPORT_DESCRIPTOR);
    size_t start = file_offset(bytes, length, image->sections, image->count, table.VirtualAddress, table.Size, 0);
    if (!table.VirtualAddress || table.Size < stride || start == SIZE_MAX) {
        return 0;
    }
    for (size_t offset = 0; contains(table.Size, offset, stride); offset += stride) {
        uint32_t name_rva;
        size_t name_offset = delayed ? sizeof(uint32_t) : offsetof(IMAGE_IMPORT_DESCRIPTOR, Name);
        memcpy(&name_rva, bytes + start + offset + name_offset, sizeof(name_rva));
        if (!name_rva) {
            for (size_t i = 0; i < stride; ++i) {
                if (bytes[start + offset + i]) {
                    return 0;
                }
            }
            return 1;
        }
        if (delayed && bytes[start + offset] != 1) {
            return 0;
        }
        size_t name = file_offset(bytes, length, image->sections, image->count, name_rva, 1, 0);
        if (name == SIZE_MAX) {
            return 0;
        }
        const char *text = (const char *)(bytes + name);
        size_t limit = length - name < 128 ? length - name : 128;
        size_t count = 0;
        while (count < limit && text[count]) {
            char value = text[count++];
            if (!library_character(value) && value != '.') {
                return 0;
            }
        }
        if (count == limit || count <= 4 || _stricmp(text + count - 4, ".dll") != 0 ||
            file_offset(bytes, length, image->sections, image->count, name_rva, count + 1, 0) == SIZE_MAX ||
            !allows_library(text, private_names)) {
            return 0;
        }
    }
    return 0;
}

int ada_extension_validate_imports(const uint8_t *bytes, size_t length, const char *private_names) {
    AdaImage image;
    return inspect_image(bytes, length, &image) &&
        validate_import_table(bytes, length, &image, IMAGE_DIRECTORY_ENTRY_IMPORT, private_names) &&
        validate_import_table(bytes, length, &image, IMAGE_DIRECTORY_ENTRY_DELAY_IMPORT, private_names) &&
        validate_forwarders(bytes, length, &image, private_names);
}

void *ada_extension_pin(const uint16_t *absolute_path, const uint8_t *expected, size_t length) {
    HANDLE file = CreateFileW(
        (const wchar_t *)absolute_path, GENERIC_READ, FILE_SHARE_READ, NULL,
        OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, NULL
    );
    if (file == INVALID_HANDLE_VALUE) {
        return NULL;
    }
    BY_HANDLE_FILE_INFORMATION info;
    LARGE_INTEGER size;
    if (!GetFileInformationByHandle(file, &info) ||
        (info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) ||
        !GetFileSizeEx(file, &size) || (uint64_t)size.QuadPart != length) {
        CloseHandle(file);
        return NULL;
    }
    uint8_t buffer[16384];
    for (size_t offset = 0; offset < length;) {
        DWORD chunk = (DWORD)((length - offset < sizeof(buffer)) ? length - offset : sizeof(buffer));
        DWORD count;
        if (!ReadFile(file, buffer, chunk, &count, NULL) || count != chunk ||
            memcmp(buffer, expected + offset, chunk)) {
            CloseHandle(file);
            return NULL;
        }
        offset += count;
    }
    return file;
}

void ada_extension_unpin(void *file) {
    CloseHandle(file);
}

static HMODULE load_package_library(const wchar_t *path) {
    return LoadLibraryExW(path, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
}

int ada_extension_load_dependency(const uint16_t *absolute_path) {
    /* Hold declared private libraries for the game process, including delayed imports. */
    return load_package_library((const wchar_t *)absolute_path) != NULL;
}

AdaLoadedExtension *ada_extension_open(
    const uint16_t *absolute_path, const char *package_id, uint32_t api_revision,
    uint32_t abi, const AdaExtensionHostV2 *host, int32_t *failure
) {
    const wchar_t *path = (const wchar_t *)absolute_path;
    const wchar_t *basename = wcsrchr(path, L'\\');
    basename = basename ? basename + 1 : path;
    if (GetModuleHandleW(basename)) {
        *failure = ADA_EXTENSION_LOAD_ALREADY_LOADED;
        return NULL;
    }
    HMODULE library = load_package_library(path);
    if (!library) {
        *failure = ADA_EXTENSION_LOAD_LIBRARY;
        return NULL;
    }
    /* A game process owns the DLL for its remaining lifetime. */
    FARPROC initialize = NULL;
    if (abi == ADA_EXTENSION_ABI_V1) {
        initialize = GetProcAddress(library, "ada_plugin_init_v1");
    } else if (abi == ADA_EXTENSION_ABI_V2 && host) {
        initialize = GetProcAddress(library, "ada_plugin_init_v2");
    }
    if (!initialize) {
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
        ? ((AdaExtensionInitV1)initialize)(table) : ((AdaExtensionInitV2)initialize)(host, table);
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
