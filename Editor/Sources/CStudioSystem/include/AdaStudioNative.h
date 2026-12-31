#ifndef ADA_STUDIO_NATIVE_V1_H
#define ADA_STUDIO_NATIVE_V1_H

#include <stdint.h>

#if defined(_WIN32)
#define ADA_STUDIO_EXPORT __declspec(dllexport)
#else
#define ADA_STUDIO_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* A fixed-width C adapter ABI. Signatures specify how to interpret each slot.
   All input spans are borrowed for one call. The adapter keeps returned text
   and byte spans alive through the return, until its next invocation.
   A pointer result stays valid until its declared release operation. */
typedef struct {
    int64_t integer;
    double number;
    void *address;
    uint64_t length;
} AdaStudioValue;

typedef int32_t (*AdaStudioInvoke)(const AdaStudioValue *arguments, uint32_t count, AdaStudioValue *result);

typedef struct {
    const char *name;
    const char *signature;
    AdaStudioInvoke invoke;
} AdaStudioFunction;

typedef struct {
    uint32_t version;
    uint32_t count;
    const AdaStudioFunction *functions;
} AdaStudioAdapter;

/* The only public entry point. Tables and names must remain valid until unload. */
#ifdef ADA_STUDIO_ADAPTER
ADA_STUDIO_EXPORT const AdaStudioAdapter *ada_studio_v1(void);
#endif

#ifdef __cplusplus
}
#endif
#endif
