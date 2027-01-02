#pragma once
#include "AdaOpenXR.h"
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#ifdef __ANDROID__
#include <android/native_activity.h>
#include <dlfcn.h>
#define XR_USE_PLATFORM_ANDROID
#else
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#define XR_USE_GRAPHICS_API_VULKAN
#define XR_NO_PROTOTYPES
#include <openxr/openxr.h>
#include <openxr/openxr_platform.h>

#define AX_FUNCTIONS(F) \
 F(DestroyInstance) F(GetSystem) F(GetVulkanGraphicsRequirements2KHR) F(CreateVulkanInstanceKHR) \
 F(GetVulkanGraphicsDevice2KHR) F(CreateVulkanDeviceKHR) F(CreateSession) F(DestroySession) \
 F(CreateReferenceSpace) F(DestroySpace) F(EnumerateViewConfigurationViews) F(EnumerateSwapchainFormats) \
 F(CreateSwapchain) F(DestroySwapchain) F(EnumerateSwapchainImages) F(AcquireSwapchainImage) \
 F(WaitSwapchainImage) F(ReleaseSwapchainImage) F(PollEvent) F(BeginSession) F(EndSession) \
 F(WaitFrame) F(BeginFrame) F(EndFrame) F(LocateViews) F(LocateSpace) F(StringToPath) \
 F(CreateActionSet) F(DestroyActionSet) F(CreateAction) F(CreateActionSpace) F(SuggestInteractionProfileBindings) \
 F(AttachSessionActionSets) F(SyncActions) F(GetActionStatePose) F(GetActionStateBoolean) \
 F(GetActionStateFloat) F(GetActionStateVector2f) F(ApplyHapticFeedback) F(StopHapticFeedback) F(GetCurrentInteractionProfile)
#define DECLARE(name) PFN_xr##name name;
typedef struct {
    XrSwapchain chain;
    XrSwapchainImageVulkanKHR *images;
    uint32_t count;
    XrCompositionLayerProjectionView layer;
    bool waited;
} AXTarget;
enum { Grip, Aim, Select, Squeeze, Stick, Click, Primary, Secondary, Vibration, ActionCount };
struct AXRuntime {
    AX_FUNCTIONS(DECLARE)
    PFN_xrGetInstanceProcAddr get;
    PFN_xrCreateHandTrackerEXT createTracker;
    PFN_xrDestroyHandTrackerEXT destroyTracker;
    PFN_xrLocateHandJointsEXT locateJoints;
    XrHandTrackerEXT trackers[2];
    bool handTracking, handSource;
    PFN_vkGetInstanceProcAddr vk;
    void *library;
    char error[256];
    XrInstance instance;
    XrSystemId system;
    XrSession session;
    XrSessionState state;
    XrSpace origin, head, poses[2][2];
    XrActionSet actions;
    XrAction action[ActionCount];
    XrPath side[2], profile[2];
    AXTarget targets[2];
    XrFrameState frame;
    XrTime resetTime;
    XrPosef rebase;
    uint32_t version;
    bool pico, running, begun, floor, focused, reset, rgba;
#ifdef __ANDROID__
    JavaVM *vm;
    jobject activity;
#endif
};
static inline bool fail(AXRuntime *r, const char *what, int code) {
    if (code == XR_ERROR_FORM_FACTOR_UNAVAILABLE) {
        snprintf(r->error, sizeof(r->error), "No headset available (%d). Connect and wake the headset, then relaunch the game.", code);
    } else if (code == XR_ERROR_RUNTIME_UNAVAILABLE) {
        snprintf(r->error, sizeof(r->error), "No active OpenXR runtime (%d). Check the runtime installation and selection, then relaunch.", code);
    } else {
        snprintf(r->error, sizeof(r->error), "%s (%d). Check the active OpenXR runtime, headset connection and Vulkan support.", what, code);
    }
    return false;
}
#define CHECK(call) do { XrResult status = (call); if (XR_FAILED(status)) return fail(r, #call, status); } while (0)
static inline AXPose pose(XrPosef p) {
    return (AXPose){{p.position.x,p.position.y,p.position.z},p.orientation.x,p.orientation.y,p.orientation.z,p.orientation.w};
}
bool ax_actions(AXRuntime *r);
bool ax_input(AXRuntime *r, AXFrame *frame);
void ax_start_hands(AXRuntime *r);
void ax_locate_hands(AXRuntime *r, AXFrame *frame);
void ax_stop_hands(AXRuntime *r);
