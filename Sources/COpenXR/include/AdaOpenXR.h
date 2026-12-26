#pragma once
#include <stdint.h>
#include <stdbool.h>

typedef struct AXRuntime AXRuntime;
typedef struct { float x,y,z; } AXVector;
typedef struct { AXVector position; float x,y,z,w; } AXPose;
typedef struct {
    AXPose pose;
    float left,right,down,up;
    uint32_t width,height;
    uint64_t image;
    bool rgba;
} AXEye;
typedef struct {
    AXPose grip, aim;
    AXVector velocity;
    float trigger, squeeze, stickX, stickY;
    bool gripValid, aimValid, velocityValid, primary, secondary, click, reset;
    uint32_t active;
} AXHand;
typedef struct {
    AXPose pose;
    float radius;
    bool valid;
} AXJoint;
typedef struct { AXJoint joints[26]; } AXSkeleton;
static inline AXJoint ax_joint(const AXSkeleton *hand, uint32_t index) {
    return hand->joints[index];
}
typedef struct {
    AXEye left, right;
    AXHand hands[2];
    AXSkeleton skeletons[2];
    AXPose head, rebase;
    int64_t time;
    bool focused, visible, floor, reset;
} AXFrame;

AXRuntime *ax_alloc(void);
const char *ax_error(AXRuntime *);
bool ax_open(AXRuntime *, void *activity);
uint32_t ax_version(AXRuntime *);
int32_t ax_instance(AXRuntime *, const void *getProc, const void *info, uintptr_t *out);
uintptr_t ax_gpu(AXRuntime *, uintptr_t instance);
int32_t ax_device(AXRuntime *, uintptr_t physical, const void *info, uintptr_t *out);
bool ax_bind(AXRuntime *, uintptr_t instance, uintptr_t physical, uintptr_t device, uint32_t family);
// -1 failure, 0 idle, 1 running, 2 exit.
int ax_poll(AXRuntime *);
bool ax_wait(AXRuntime *);
bool ax_begin(AXRuntime *, AXFrame *, bool resumed);
bool ax_end(AXRuntime *, bool submit);
void ax_pulse(AXRuntime *, int side, float strength, float seconds);
void ax_close(AXRuntime *);
