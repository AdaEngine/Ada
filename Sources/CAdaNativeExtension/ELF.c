#include "AdaNativeExtension.h"
#include <stdbool.h>
#include <string.h>

/* Read ELF64 little-endian records without depending on the host's elf.h. */
typedef struct {
    const uint8_t *bytes;
    size_t size;
    uint64_t sections;
    uint16_t count;
} AdaELF;

static uint64_t le(const uint8_t *p, unsigned width) {
    uint64_t result = 0;
    for (unsigned index = 0; index < width; ++index) result |= (uint64_t)p[index] << (8 * index);
    return result;
}

static const uint8_t *at(const AdaELF *elf, uint64_t offset, uint64_t length) {
    if (offset > elf->size || length > elf->size - offset) return NULL;
    return elf->bytes + offset;
}

static const uint8_t *section(const AdaELF *elf, uint64_t index) {
    return index < elf->count ? at(elf, elf->sections + index * 64, 64) : NULL;
}

static const uint8_t *extent(const AdaELF *elf, const uint8_t *record) {
    return at(elf, le(record + 24, 8), le(record + 32, 8));
}

static const char *cstring(const uint8_t *start, uint64_t size, uint64_t index) {
    if (index >= size || !memchr(start + index, 0, (size_t)(size - index))) return NULL;
    return (const char *)(start + index);
}

static uint64_t android_api(const AdaELF *elf, const uint8_t *record) {
    const uint8_t *note = extent(elf, record);
    uint64_t size = le(record + 32, 8);
    while (note && size >= 12) {
        uint64_t name = le(note, 4), desc = le(note + 4, 4);
        uint64_t name_padding = (name + 3) & ~UINT64_C(3);
        uint64_t len = 12 + name_padding + ((desc + 3) & ~UINT64_C(3));
        if (len > size) return false;
        if (name == 8 && desc >= 4 && le(note + 8, 4) == 1 && !memcmp(note + 12, "Android", 8)) return le(note + 12 + name_padding, 4);
        note += len;
        size -= len;
    }
    return false;
}

static bool system_library(const char *name, bool android) {
    static const char *linux_names[] = {
        "ld-linux-x86-64.so.2", "libc.so.6", "libm.so.6", "libdl.so.2", "libpthread.so.0",
        "librt.so.1", "libgcc_s.so.1", "libstdc++.so.6"
    };
    static const char *android_names[] = {
        "libc.so", "libm.so", "libdl.so", "liblog.so", "libandroid.so",
        "libvulkan.so", "libEGL.so", "libGLESv2.so", "libOpenSLES.so"
    };
    const char *const *names = android ? android_names : linux_names;
    size_t count = android ? sizeof(android_names) / sizeof(*android_names) : sizeof(linux_names) / sizeof(*linux_names);
    for (size_t index = 0; index < count; ++index)
        if (!strcmp(name, names[index])) return true;
    return false;
}

static bool allowed_library(const char *name, const char *private_names, bool android) {
    if (!name || !*name || strpbrk(name, "/\\:\n\r")) return false;
    if (system_library(name, android)) return true;
    const size_t name_length = strlen(name);
    while (private_names && *private_names) {
        const char *end = strchr(private_names, '\n');
        size_t length = end ? (size_t)(end - private_names) : strlen(private_names);
        if (length == name_length && !memcmp(private_names, name, length)) return true;
        private_names = end ? end + 1 : NULL;
    }
    return false;
}

static bool virtual_file_offset(const AdaELF *elf, const uint8_t *programs, uint16_t count,
                                uint64_t address, uint64_t length, uint64_t expected) {
    for (uint16_t index = 0; index < count; ++index) {
        const uint8_t *p = programs + index * 56;
        uint64_t base = le(p + 16, 8), file_size = le(p + 32, 8), offset = le(p + 8, 8);
        if (le(p, 4) != 1 || address < base || address - base > file_size || length > file_size - (address - base)) continue;
        if (offset <= expected && expected - offset == address - base && at(elf, expected, length)) return true;
    }
    return false;
}

int ada_extension_validate_elf(const uint8_t *bytes, size_t size, uint32_t target, uint32_t entry_abi,
                               const char *private_names, const char *filename) {
    if (target != ADA_EXTENSION_TARGET_LINUX_X64 && target != ADA_EXTENSION_TARGET_ANDROID_ARM64) return 0;
    const bool android = target == ADA_EXTENSION_TARGET_ANDROID_ARM64;
    if (!bytes || size < 64 || memcmp(bytes, "\x7f" "ELF\x02\x01\x01", 7) ||
        (bytes[7] != 0 && (android || bytes[7] != 3)) || /* System V, or GNU on Linux. */
        le(bytes + 16, 2) != 3 || le(bytes + 18, 2) != (android ? 183u : 62u) ||
        le(bytes + 54, 2) != 56 || le(bytes + 58, 2) != 64) return 0;
    AdaELF elf = {bytes, size, le(bytes + 40, 8), (uint16_t)le(bytes + 60, 2)};
    uint16_t program_count = (uint16_t)le(bytes + 56, 2);
    const uint8_t *programs = at(&elf, le(bytes + 32, 8), (uint64_t)program_count * 56);
    if (!programs || !elf.count || !at(&elf, elf.sections, (uint64_t)elf.count * 64)) return 0;
    const uint8_t *dynamic_section = NULL, *symbols = NULL, *dynamic_program = NULL;
    uint64_t minimum_android_api = 0;
    for (uint16_t index = 0; index < elf.count; ++index) {
        const uint8_t *record = section(&elf, index);
        switch (le(record + 4, 4)) {
        case 6: if (dynamic_section) return 0; dynamic_section = record; break;
        case 7: {
            uint64_t api = android_api(&elf, record);
            if (api) minimum_android_api = api;
            break;
        }
        case 11: if (symbols) return 0; symbols = record; break;
        default: break;
        }
    }
    for (uint16_t index = 0; index < program_count; ++index) {
        const uint8_t *p = programs + index * 56;
        if (le(p, 4) == 2) {
            if (dynamic_program) return 0;
            dynamic_program = p;
        }
        if (le(p, 4) == 3) return 0; /* A shared library never supplies PT_INTERP. */
    }
    if ((android ? minimum_android_api < 21 || minimum_android_api > 29 : minimum_android_api != 0) || !dynamic_section || !dynamic_program || !symbols ||
        le(dynamic_section + 24, 8) != le(dynamic_program + 8, 8) ||
        le(dynamic_section + 32, 8) != le(dynamic_program + 32, 8)) return 0;
    const uint8_t *strings_section = section(&elf, le(dynamic_section + 40, 4));
    if (!strings_section || le(strings_section + 4, 4) != 3 ||
        le(dynamic_section + 40, 4) != le(symbols + 40, 4) ||
        le(symbols + 56, 8) != 24 || le(dynamic_section + 56, 8) != 16) return 0;
    const uint8_t *strings = extent(&elf, strings_section), *dynamic = extent(&elf, dynamic_section);
    const uint8_t *entries = extent(&elf, symbols);
    uint64_t strings_size = le(strings_section + 32, 8), dynamic_size = le(dynamic_section + 32, 8);
    uint64_t symbol_size = le(symbols + 32, 8);
    if (!strings || !dynamic || !entries || dynamic_size % 16 || symbol_size % 24) return 0;
    bool saw_strings = false, saw_symbols = false, saw_size = false, saw_end = false;
    bool saw_soname = false;
    for (uint64_t offset = 0; offset < dynamic_size; offset += 16) {
        uint64_t tag = le(dynamic + offset, 8), value = le(dynamic + offset + 8, 8);
        const char *name;
        if (tag == 0) { saw_end = true; break; }
        switch (tag) {
        case 1:
            if (!allowed_library(cstring(strings, strings_size, value), private_names, android)) return 0;
            break;
        case 5:
            if (saw_strings || !virtual_file_offset(&elf, programs, program_count, value, strings_size, le(strings_section + 24, 8))) return 0;
            saw_strings = true;
            break;
        case 6:
            if (saw_symbols || !virtual_file_offset(&elf, programs, program_count, value, symbol_size, le(symbols + 24, 8))) return 0;
            saw_symbols = true;
            break;
        case 10:
            if (saw_size || value != strings_size) return 0;
            saw_size = true;
            break;
        case 14:
            name = cstring(strings, strings_size, value);
            if (saw_soname || !name || (filename && strcmp(name, filename))) return 0;
            saw_soname = true;
            break;
        case 15: case 29:
            name = cstring(strings, strings_size, value);
            if (!name || strcmp(name, "$ORIGIN")) return 0;
            break;
        case 0x7ffffffd: case 0x7fffffff: return 0; /* DT_AUXILIARY, DT_FILTER */
        default: break;
        }
    }
    if (!saw_end || !saw_strings || !saw_symbols || !saw_size || (!entry_abi && !saw_soname)) return 0;
    if (filename && system_library(filename, android)) return 0;
    if (!entry_abi) return 1;
    const char *entry = entry_abi == ADA_EXTENSION_ABI_V1 ? "ada_plugin_init_v1" :
                        entry_abi == ADA_EXTENSION_ABI_V2 ? "ada_plugin_init_v2" : NULL;
    if (!entry) return 0;
    for (uint64_t offset = 0; offset < symbol_size; offset += 24) {
        const uint8_t *symbol = entries + offset;
        const char *name = cstring(strings, strings_size, le(symbol, 4));
        const uint8_t *owner = section(&elf, le(symbol + 6, 2));
        unsigned visibility = symbol[5] & 3;
        if (name && !strcmp(name, entry) && owner && (le(owner + 8, 8) & 4) &&
            (symbol[4] >> 4) == 1 && (symbol[4] & 15) == 2 && (visibility == 0 || visibility == 3)) {
            uint64_t address = le(symbol + 8, 8), start = le(owner + 16, 8);
            return address >= start && address - start < le(owner + 32, 8);
        }
    }
    return 0;
}
