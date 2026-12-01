#ifndef ADA_WINDOWS_FILE_DROP_H
#define ADA_WINDOWS_FILE_DROP_H

#include <stdint.h>

typedef enum AdaWindowsFileDropPhase {
    AdaWindowsFileDropEnter,
    AdaWindowsFileDropMove,
    AdaWindowsFileDropLeave,
    AdaWindowsFileDropCommit
} AdaWindowsFileDropPhase;

typedef int32_t (*AdaWindowsFileDropCallback)(
    void *context, AdaWindowsFileDropPhase phase, float x, float y, void *files, int32_t canCopy
);

/// Consumes the context and releases it exactly once, including on registration failure.
int32_t adaWindowsRegisterFileDrop(
    void *window, void *context, AdaWindowsFileDropCallback callback, void (*releaseContext)(void *)
);
void adaWindowsRevokeFileDrop(void *window);

/// Path lengths exclude the terminating null code unit.
uint32_t adaWindowsFileDropCount(void *files);
uint32_t adaWindowsFileDropPath(void *files, uint32_t index, uint16_t *path, uint32_t capacity);

#endif
