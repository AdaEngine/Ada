#define _GNU_SOURCE 1
#include "AdaNativeExtension.h"

#if defined(__linux__)
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#if defined(__ANDROID__)
#include <android/dlext.h>
#else
#include <sys/mman.h>
#endif

#include "ExtensionSession.h"

typedef struct {
    int fd;
    bool loaded;
} AdaPOSIXPin;

void *ada_extension_pin_posix(const char *path, const uint8_t *expected, size_t length) {
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return NULL;
    struct stat status;
    if (fstat(fd, &status) || !S_ISREG(status.st_mode) || (uint64_t)status.st_size != length) {
        close(fd);
        return NULL;
    }
    uint8_t buffer[16384];
    for (size_t offset = 0; offset < length;) {
        size_t chunk = length - offset < sizeof(buffer) ? length - offset : sizeof(buffer);
        ssize_t count = read(fd, buffer, chunk);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0 || memcmp(buffer, expected + offset, (size_t)count)) {
            close(fd);
            return NULL;
        }
        offset += (size_t)count;
    }
#if !defined(__ANDROID__)
    close(fd);
    fd = memfd_create("ada-extension", MFD_CLOEXEC | MFD_ALLOW_SEALING);
    if (fd < 0) return NULL;
    for (size_t offset = 0; offset < length;) {
        ssize_t count = write(fd, expected + offset, length - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) {
            close(fd);
            return NULL;
        }
        offset += (size_t)count;
    }
    if (fcntl(fd, F_ADD_SEALS, F_SEAL_WRITE | F_SEAL_GROW | F_SEAL_SHRINK | F_SEAL_SEAL) < 0) {
        close(fd);
        return NULL;
    }
#endif
    if (lseek(fd, 0, SEEK_SET) < 0) { close(fd); return NULL; }
    AdaPOSIXPin *pin = calloc(1, sizeof(*pin));
    if (!pin) { close(fd); return NULL; }
    pin->fd = fd;
    return pin;
}

void ada_extension_unpin_posix(void *context) {
    AdaPOSIXPin *pin = context;
#if defined(__ANDROID__)
    close(pin->fd);
#else
    /* Keep a loaded path's descriptor number stable for the lifetime of the image. */
    if (!pin->loaded) close(pin->fd);
#endif
    free(pin);
}

static void *load(const char *path, AdaPOSIXPin *pin) {
    if (!path || !pin || pin->loaded) return NULL;
#if defined(__ANDROID__)
    const android_dlextinfo info = {.flags = ANDROID_DLEXT_USE_LIBRARY_FD, .library_fd = pin->fd};
    void *library = android_dlopen_ext(path, RTLD_NOW | RTLD_LOCAL, &info);
#else
    char descriptor[64];
    int length = snprintf(descriptor, sizeof(descriptor), "/proc/self/fd/%d", pin->fd);
    if (length <= 0 || (size_t)length >= sizeof(descriptor)) return NULL;
    void *library = dlopen(descriptor, RTLD_NOW | RTLD_LOCAL);
#endif
    pin->loaded = library != NULL;
    return library;
}

int ada_extension_load_dependency_posix(const char *path, void *pin) {
    return load(path, pin) != NULL;
}

AdaLoadedExtension *ada_extension_open_posix(
    const char *path, void *pin, const char *package_id, uint32_t api_revision,
    uint32_t abi, const AdaExtensionHostV2 *host, int32_t *failure
) {
    void *library = load(path, pin);
    if (!library) {
        *failure = ADA_EXTENSION_LOAD_LIBRARY;
        return NULL;
    }
    return initialize_session(
        abi == ADA_EXTENSION_ABI_V1 ? (AdaExtensionInitV1)dlsym(library, "ada_plugin_init_v1") : NULL,
        abi == ADA_EXTENSION_ABI_V2 ? (AdaExtensionInitV2)dlsym(library, "ada_plugin_init_v2") : NULL,
        package_id, api_revision, abi, host, failure
    );
}
#endif
