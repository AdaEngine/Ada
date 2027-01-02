// Exercise production frame ownership against deterministic OpenXR callbacks.
#include "Internal.h"

static int acquired, released, ended, layers;
static bool failSecond, invalidViews, failWait;
static int destroyed;
static bool emulated;
static XrResult XRAPI_CALL trackedHand(XrHandTrackerEXT tracker, const XrHandJointsLocateInfoEXT *info,
                                      XrHandJointLocationsEXT *locations) {
    if (info->time != 123 || locations->jointCount != 26) return XR_ERROR_TIME_INVALID;
    locations->isActive = true;
    XrHandTrackingDataSourceStateEXT *source = locations->next;
    if (source) {
        source->isActive = true;
        source->dataSource = emulated ? XR_HAND_TRACKING_DATA_SOURCE_CONTROLLER_EXT : XR_HAND_TRACKING_DATA_SOURCE_UNOBSTRUCTED_EXT;
    }
    XrHandJointLocationEXT *tip = &locations->jointLocations[XR_HAND_JOINT_INDEX_TIP_EXT];
    tip->locationFlags = 15;
    tip->pose.orientation.w = 1;
    tip->pose.position.x = 0.125f;
    locations->jointLocations[0].locationFlags = XR_SPACE_LOCATION_POSITION_VALID_BIT;
    return XR_SUCCESS;
}
static XrResult XRAPI_CALL destroyHand(XrHandTrackerEXT tracker) { destroyed++; return XR_SUCCESS; }

static XrResult XRAPI_CALL begin(XrSession session, const XrFrameBeginInfo *info) { return XR_SUCCESS; }
static XrResult XRAPI_CALL locate(XrSession session, const XrViewLocateInfo *info, XrViewState *state,
                                   uint32_t capacity, uint32_t *count, XrView *views) {
    *count = 2;
    state->viewStateFlags = XR_VIEW_STATE_POSITION_VALID_BIT | XR_VIEW_STATE_ORIENTATION_VALID_BIT;
    if (invalidViews) state->viewStateFlags &= ~XR_VIEW_STATE_POSITION_VALID_BIT;
    return XR_SUCCESS;
}
static XrResult XRAPI_CALL head(XrSpace space, XrSpace base, XrTime time, XrSpaceLocation *location) {
    location->locationFlags = XR_SPACE_LOCATION_POSITION_VALID_BIT | XR_SPACE_LOCATION_ORIENTATION_VALID_BIT;
    return XR_SUCCESS;
}
static XrResult XRAPI_CALL acquire(XrSwapchain chain, const XrSwapchainImageAcquireInfo *info, uint32_t *index) {
    *index = 0;
    acquired++;
    return failSecond && acquired == 2 ? XR_ERROR_RUNTIME_FAILURE : XR_SUCCESS;
}
static XrResult XRAPI_CALL waitForImage(XrSwapchain chain, const XrSwapchainImageWaitInfo *info) {
    return failWait && acquired==2 ? XR_ERROR_SESSION_LOST : XR_SUCCESS;
}
static XrResult XRAPI_CALL release(XrSwapchain chain, const XrSwapchainImageReleaseInfo *info) {
    released++;
    return XR_SUCCESS;
}
static XrResult XRAPI_CALL end(XrSession session, const XrFrameEndInfo *info) {
    ended++;
    layers = info->layerCount;
    return XR_SUCCESS;
}
#define EXPECT(expr) do { if (!(expr)) { fprintf(stderr,"Frame expectation failed: %s\n",#expr); return 1; } } while (0)

int main(void) {
    AXRuntime r = {0};
    EXPECT(!fail(&r,"xrGetSystem",XR_ERROR_FORM_FACTOR_UNAVAILABLE));
    EXPECT(strstr(ax_error(&r),"No headset") != NULL);
    EXPECT(!fail(&r,"xrCreateInstance",XR_ERROR_RUNTIME_UNAVAILABLE));
    EXPECT(strstr(ax_error(&r),"No active OpenXR runtime") != NULL);
    r.BeginFrame = begin;
    r.EndFrame = end;
    r.LocateViews = locate;
    r.LocateSpace = head;
    r.AcquireSwapchainImage = acquire;
    r.WaitSwapchainImage = waitForImage;
    r.ReleaseSwapchainImage = release;
    r.state = XR_SESSION_STATE_VISIBLE;
    XrSwapchainImageVulkanKHR images[2] = {0};
    for (int i=0;i<2;i++) {
        r.targets[i].count=1;
        r.targets[i].images=&images[i];
    }
    AXFrame frame;
    ax_start_hands(&r);
    EXPECT(!r.trackers[0] && !r.trackers[1]);
    r.trackers[0]=(XrHandTrackerEXT)(uintptr_t)1;
    r.locateJoints=trackedHand;
    r.destroyTracker=destroyHand;
    r.handSource=true;
    frame=(AXFrame){0};
    frame.time=123;
    ax_locate_hands(&r,&frame);
    EXPECT(frame.skeletons[0].joints[XR_HAND_JOINT_INDEX_TIP_EXT].valid);
    EXPECT(frame.skeletons[0].joints[XR_HAND_JOINT_INDEX_TIP_EXT].pose.position.x==0.125f);
    EXPECT(!frame.skeletons[1].joints[XR_HAND_JOINT_INDEX_TIP_EXT].valid && !frame.skeletons[0].joints[0].valid);
    emulated=true;
    ax_locate_hands(&r,&frame);
    EXPECT(!frame.skeletons[0].joints[XR_HAND_JOINT_INDEX_TIP_EXT].valid);
    ax_stop_hands(&r);
    ax_stop_hands(&r);
    EXPECT(destroyed==1 && !r.trackers[0]);
    EXPECT(ax_begin(&r,&frame,true) && !frame.visible);
    EXPECT(ax_end(&r,true) && !layers && !acquired && !released && ended==1);
    r.frame.shouldRender=true;
    failSecond=true;
    EXPECT(!ax_begin(&r,&frame,true));
    EXPECT(ax_end(&r,false) && !layers && released==1 && ended==2);
    EXPECT(ax_end(&r,false) && released==1 && ended==2);
    failSecond=false;
    EXPECT(ax_begin(&r,&frame,true) && frame.visible && !frame.focused);
    EXPECT(ax_end(&r,true) && layers==1 && released==3 && ended==3);
    acquired = 0;
    r.frame.predictedDisplayTime = 99;
    r.resetTime = 100;
    r.rebase.position.x = 2;
    r.rebase.orientation.w = 1;
    invalidViews = true;
    EXPECT(ax_begin(&r,&frame,true) && !frame.visible && !frame.reset && acquired==0);
    EXPECT(ax_end(&r,true) && !layers && ended==4);
    r.frame.predictedDisplayTime++;
    EXPECT(ax_begin(&r,&frame,false) && frame.reset && frame.rebase.position.x==2 && !frame.visible);
    EXPECT(ax_end(&r,true) && !layers && ended==5 && acquired==0);
    invalidViews = false;
    failWait = true;
    EXPECT(!ax_begin(&r,&frame,true) && !frame.reset && acquired==2);
    EXPECT(ax_end(&r,true) && !layers && released==4 && ended==6);
    return 0;
}
