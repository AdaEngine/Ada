#include "Internal.h"

AXRuntime *ax_alloc(void) { return calloc(1, sizeof(AXRuntime)); }
const char *ax_error(AXRuntime *r) { return r->error; }
uint32_t ax_version(AXRuntime *r) { return r->version; }

#define LOAD(handle, name, dest) CHECK(r->get(handle, "xr" #name, (PFN_xrVoidFunction *)&dest))
#define LOAD_INSTANCE(name) LOAD(r->instance, name, r->name);

bool ax_open(AXRuntime *r, void *activity) {
    const char *names[5] = { XR_KHR_VULKAN_ENABLE2_EXTENSION_NAME };
    uint32_t enabled = 1;
    XrInstanceCreateInfo info = {XR_TYPE_INSTANCE_CREATE_INFO};
#ifdef __ANDROID__
    ANativeActivity *a = activity;
    if (!a) return fail(r, "Android activity missing", 0);
    r->vm = a->vm;
    r->activity = (*a->env)->NewGlobalRef(a->env, a->clazz);
    if (!r->activity) return fail(r, "Cannot retain Android activity", 0);
    r->library = dlopen("libopenxr_loader.so", RTLD_NOW | RTLD_LOCAL);
    if (r->library) r->get = (PFN_xrGetInstanceProcAddr)dlsym(r->library, "xrGetInstanceProcAddr");
#else
    r->library = LoadLibraryExW(L"openxr_loader.dll", NULL, LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (r->library) r->get = (PFN_xrGetInstanceProcAddr)GetProcAddress(r->library, "xrGetInstanceProcAddr");
#endif
    if (!r->get) return fail(r, "Missing Khronos loader. Repackage with Tools/OpenXR/sdk.py", 0);
#ifdef __ANDROID__
    PFN_xrInitializeLoaderKHR initialize;
    LOAD(XR_NULL_HANDLE, InitializeLoaderKHR, initialize);
    XrLoaderInitInfoAndroidKHR init = {XR_TYPE_LOADER_INIT_INFO_ANDROID_KHR, NULL, r->vm, r->activity};
    CHECK(initialize((const XrLoaderInitInfoBaseHeaderKHR *)&init));
    XrInstanceCreateInfoAndroidKHR android = {XR_TYPE_INSTANCE_CREATE_INFO_ANDROID_KHR, NULL, r->vm, r->activity};
    info.next = &android;
    names[enabled++] = XR_KHR_ANDROID_CREATE_INSTANCE_EXTENSION_NAME;
#endif
    PFN_xrEnumerateInstanceExtensionProperties enumerate;
    PFN_xrCreateInstance create;
    LOAD(XR_NULL_HANDLE, EnumerateInstanceExtensionProperties, enumerate);
    LOAD(XR_NULL_HANDLE, CreateInstance, create);
    uint32_t count = 0;
    CHECK(enumerate(NULL, 0, &count, NULL));
    if (!count || count > 4096) return fail(r, "Invalid runtime extensions", count);
    XrExtensionProperties *extensions = calloc(count, sizeof(*extensions));
    if (!extensions) return fail(r, "Extension allocation failed", count);
    for (uint32_t i=0; i<count; i++) extensions[i].type = XR_TYPE_EXTENSION_PROPERTIES;
    XrResult status = enumerate(NULL, count, &count, extensions);
    bool vulkan = false;
    if (XR_SUCCEEDED(status)) {
        for (uint32_t i=0; i<count; i++) {
            const char *name = extensions[i].extensionName;
            if (!strcmp(name, names[0])) vulkan = true;
            if (!strcmp(name, XR_BD_CONTROLLER_INTERACTION_EXTENSION_NAME)) r->pico = true;
#ifndef ADA_XR_NO_HAND_TRACKING
            if (!strcmp(name, XR_EXT_HAND_TRACKING_EXTENSION_NAME)) r->handTracking = true;
            if (!strcmp(name, XR_EXT_HAND_TRACKING_DATA_SOURCE_EXTENSION_NAME)) r->handSource = true;
#endif
        }
    }
    free(extensions);
    if (!vulkan) return fail(r, "Runtime needs XR_KHR_vulkan_enable2", status);
    if (r->pico) names[enabled++] = XR_BD_CONTROLLER_INTERACTION_EXTENSION_NAME;
    if (r->handTracking) {
        names[enabled++] = XR_EXT_HAND_TRACKING_EXTENSION_NAME;
        if (r->handSource) names[enabled++] = XR_EXT_HAND_TRACKING_DATA_SOURCE_EXTENSION_NAME;
    }
    info.enabledExtensionCount = enabled;
    info.enabledExtensionNames = names;
    info.applicationInfo.apiVersion = XR_MAKE_VERSION(1,0,0);
    memcpy(info.applicationInfo.applicationName, "AdaEngine VR", sizeof("AdaEngine VR"));
    memcpy(info.applicationInfo.engineName, "AdaEngine", sizeof("AdaEngine"));
    CHECK(create(&info, &r->instance));
    AX_FUNCTIONS(LOAD_INSTANCE)
    XrSystemGetInfo system = {XR_TYPE_SYSTEM_GET_INFO, NULL, XR_FORM_FACTOR_HEAD_MOUNTED_DISPLAY};
    CHECK(r->GetSystem(r->instance, &system, &r->system));
    XrGraphicsRequirementsVulkanKHR req = {XR_TYPE_GRAPHICS_REQUIREMENTS_VULKAN_KHR};
    CHECK(r->GetVulkanGraphicsRequirements2KHR(r->instance, r->system, &req));
    XrVersion version = XR_MAKE_VERSION(1,1,0);
    if (req.minApiVersionSupported > version) version = req.minApiVersionSupported;
    if (version > req.maxApiVersionSupported) return fail(r, "Incompatible Vulkan version", 0);
    r->version = VK_MAKE_VERSION(XR_VERSION_MAJOR(version), XR_VERSION_MINOR(version), XR_VERSION_PATCH(version));
    return true;
}

int32_t ax_instance(AXRuntime *r, const void *getProc, const void *info, uintptr_t *out) {
    r->vk = (PFN_vkGetInstanceProcAddr)getProc;
    XrVulkanInstanceCreateInfoKHR ci = {XR_TYPE_VULKAN_INSTANCE_CREATE_INFO_KHR,NULL,r->system,0,r->vk,info,NULL};
    VkResult result = VK_ERROR_INITIALIZATION_FAILED;
    VkInstance instance = NULL;
    XrResult status = r->CreateVulkanInstanceKHR(r->instance,&ci,&instance,&result);
    if (XR_FAILED(status)) { fail(r,"xrCreateVulkanInstanceKHR",status); return VK_ERROR_INITIALIZATION_FAILED; }
    *out = (uintptr_t)instance;
    return result;
}

uintptr_t ax_gpu(AXRuntime *r, uintptr_t instance) {
    XrVulkanGraphicsDeviceGetInfoKHR info = {XR_TYPE_VULKAN_GRAPHICS_DEVICE_GET_INFO_KHR,NULL,r->system,(VkInstance)instance};
    VkPhysicalDevice gpu = NULL;
    CHECK(r->GetVulkanGraphicsDevice2KHR(r->instance,&info,&gpu));
    return (uintptr_t)gpu;
}

int32_t ax_device(AXRuntime *r, uintptr_t physical, const void *info, uintptr_t *out) {
    XrVulkanDeviceCreateInfoKHR ci = {XR_TYPE_VULKAN_DEVICE_CREATE_INFO_KHR,NULL,r->system,0,r->vk,(VkPhysicalDevice)physical,info,NULL};
    VkResult result = VK_ERROR_INITIALIZATION_FAILED;
    VkDevice device = NULL;
    XrResult status = r->CreateVulkanDeviceKHR(r->instance,&ci,&device,&result);
    if (XR_FAILED(status)) { fail(r,"xrCreateVulkanDeviceKHR",status); return VK_ERROR_INITIALIZATION_FAILED; }
    *out = (uintptr_t)device;
    return result;
}

static bool space(AXRuntime *r, XrReferenceSpaceType kind, XrSpace *out) {
    XrReferenceSpaceCreateInfo info = {XR_TYPE_REFERENCE_SPACE_CREATE_INFO,NULL,kind};
    info.poseInReferenceSpace.orientation.w = 1;
    return XR_SUCCEEDED(r->CreateReferenceSpace(r->session,&info,out));
}

bool ax_bind(AXRuntime *r, uintptr_t instance, uintptr_t physical, uintptr_t device, uint32_t family) {
    XrGraphicsBindingVulkanKHR binding = {XR_TYPE_GRAPHICS_BINDING_VULKAN_KHR,NULL,(VkInstance)instance,
                                          (VkPhysicalDevice)physical,(VkDevice)device,family,0};
    XrSessionCreateInfo session = {XR_TYPE_SESSION_CREATE_INFO,&binding,0,r->system};
    CHECK(r->CreateSession(r->instance,&session,&r->session));
    r->floor = space(r,XR_REFERENCE_SPACE_TYPE_STAGE,&r->origin);
    if ((!r->floor && !space(r,XR_REFERENCE_SPACE_TYPE_LOCAL,&r->origin)) || !space(r,XR_REFERENCE_SPACE_TYPE_VIEW,&r->head))
        return fail(r,"No reference space",0);
    if (!ax_actions(r)) return false;
    ax_start_hands(r);
    XrViewConfigurationView views[2] = {{XR_TYPE_VIEW_CONFIGURATION_VIEW},{XR_TYPE_VIEW_CONFIGURATION_VIEW}};
    uint32_t count;
    CHECK(r->EnumerateViewConfigurationViews(r->instance,r->system,XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO,2,&count,views));
    if (count != 2) return fail(r,"Expected two views",count);
    int64_t formats[128];
    CHECK(r->EnumerateSwapchainFormats(r->session,128,&count,formats));
    PFN_vkGetPhysicalDeviceFormatProperties properties = (PFN_vkGetPhysicalDeviceFormatProperties)r->vk(binding.instance,"vkGetPhysicalDeviceFormatProperties");
    VkFormatProperties formatSupport;
    if (!properties) return fail(r,"No Vulkan format query",0);
    // The engine tone mapper writes sRGB bytes. Match channel order and copy without re-encoding.
    int64_t format = 0;
    for (uint32_t i=0; i<count; i++) {
        if (formats[i]!=VK_FORMAT_B8G8R8A8_SRGB && formats[i]!=VK_FORMAT_R8G8B8A8_SRGB) continue;
        properties(binding.physicalDevice,(VkFormat)formats[i],&formatSupport);
        if (!(formatSupport.optimalTilingFeatures & VK_FORMAT_FEATURE_TRANSFER_DST_BIT)) continue;
        r->rgba = formats[i]==VK_FORMAT_R8G8B8A8_SRGB;
        properties(binding.physicalDevice,r->rgba ? VK_FORMAT_R8G8B8A8_UNORM : VK_FORMAT_B8G8R8A8_UNORM,&formatSupport);
        if (formatSupport.optimalTilingFeatures & VK_FORMAT_FEATURE_TRANSFER_SRC_BIT) { format=formats[i]; break; }
    }
    if (!format) return fail(r,"OpenXR requires a transferable sRGB RGBA8 or BGRA8 attachment",0);
    for (int i=0; i<2; i++) {
        AXTarget *eye = &r->targets[i];
        XrSwapchainCreateInfo sc = {XR_TYPE_SWAPCHAIN_CREATE_INFO};
        sc.usageFlags = XR_SWAPCHAIN_USAGE_COLOR_ATTACHMENT_BIT | XR_SWAPCHAIN_USAGE_TRANSFER_DST_BIT;
        sc.format = format;
        sc.width = views[i].recommendedImageRectWidth;
        sc.height = views[i].recommendedImageRectHeight;
        sc.sampleCount = sc.faceCount = sc.arraySize = sc.mipCount = 1;
        CHECK(r->CreateSwapchain(r->session,&sc,&eye->chain));
        eye->layer.type = XR_TYPE_COMPOSITION_LAYER_PROJECTION_VIEW;
        eye->layer.subImage.swapchain = eye->chain;
        eye->layer.subImage.imageRect.extent = (XrExtent2Di){sc.width,sc.height};
        CHECK(r->EnumerateSwapchainImages(eye->chain,0,&eye->count,NULL));
        if (!eye->count || eye->count>64) return fail(r,"Invalid swapchain size",eye->count);
        eye->images = calloc(eye->count,sizeof(*eye->images));
        if (!eye->images) return fail(r,"Image allocation failed",0);
        for (uint32_t j=0; j<eye->count; j++) eye->images[j].type=XR_TYPE_SWAPCHAIN_IMAGE_VULKAN_KHR;
        CHECK(r->EnumerateSwapchainImages(eye->chain,eye->count,&eye->count,(XrSwapchainImageBaseHeader *)eye->images));
    }
    return true;
}

int ax_poll(AXRuntime *r) {
    for (;;) {
        XrEventDataBuffer event = {XR_TYPE_EVENT_DATA_BUFFER};
        XrResult status = r->PollEvent(r->instance,&event);
        if (status==XR_EVENT_UNAVAILABLE) break;
        if (XR_FAILED(status) || event.type==XR_TYPE_EVENT_DATA_INSTANCE_LOSS_PENDING) {
            fail(r,"OpenXR runtime lost. Relaunch the game",status);
            return -1;
        }
        if (event.type==XR_TYPE_EVENT_DATA_REFERENCE_SPACE_CHANGE_PENDING) {
            const XrEventDataReferenceSpaceChangePending *change = (const XrEventDataReferenceSpaceChangePending *)&event;
            if (change->referenceSpaceType == (r->floor ? XR_REFERENCE_SPACE_TYPE_STAGE : XR_REFERENCE_SPACE_TYPE_LOCAL)) {
                r->resetTime = change->changeTime;
                r->rebase = change->poseValid ? change->poseInPreviousSpace : (XrPosef){0};
            }
        }
        if (event.type!=XR_TYPE_EVENT_DATA_SESSION_STATE_CHANGED) continue;
        r->state = ((XrEventDataSessionStateChanged *)&event)->state;
        if (r->state!=XR_SESSION_STATE_FOCUSED) {
            r->reset = true;
            if (r->focused) for (int i=0;i<2;i++) ax_pulse(r,i,0,0);
            r->focused = false;
        }
        if (r->state==XR_SESSION_STATE_READY && !r->running) {
            XrSessionBeginInfo begin = {XR_TYPE_SESSION_BEGIN_INFO,NULL,XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO};
            status = r->BeginSession(r->session,&begin);
            r->running = XR_SUCCEEDED(status);
        } else if (r->state==XR_SESSION_STATE_STOPPING && r->running) {
            status = r->EndSession(r->session);
            r->running = false;
        } else if (r->state==XR_SESSION_STATE_EXITING) return 2;
        else if (r->state==XR_SESSION_STATE_LOSS_PENDING) {
            fail(r,"Session lost. Reconnect and relaunch",0);
            return -1;
        }
        if (XR_FAILED(status)) { fail(r,"OpenXR session transition",status); return -1; }
    }
    return r->running ? 1 : 0;
}

bool ax_wait(AXRuntime *r) {
    r->frame = (XrFrameState){XR_TYPE_FRAME_STATE};
    CHECK(r->WaitFrame(r->session,NULL,&r->frame));
    return true;
}

bool ax_begin(AXRuntime *r, AXFrame *out, bool resumed) {
    *out = (AXFrame){0};
    CHECK(r->BeginFrame(r->session,NULL));
    r->begun = true;
    out->time = r->frame.predictedDisplayTime;
    out->floor = r->floor;
    if (r->resetTime && out->time>=r->resetTime) {
        out->rebase = pose(r->rebase);
        r->resetTime = 0;
        r->reset = true;
    }
    out->reset = r->reset;
    r->reset = false;
    bool focused = resumed && r->state==XR_SESSION_STATE_FOCUSED;
    if (r->focused && !focused) {
        for (int i=0;i<2;i++) ax_pulse(r,i,0,0);
    }
    r->focused = focused;
    if (!resumed || !r->frame.shouldRender ||
        (r->state!=XR_SESSION_STATE_VISIBLE && !focused)) return true;
    XrViewLocateInfo locate = {XR_TYPE_VIEW_LOCATE_INFO,NULL,XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO,out->time,r->origin};
    XrViewState state = {XR_TYPE_VIEW_STATE};
    XrView views[2] = {{XR_TYPE_VIEW},{XR_TYPE_VIEW}};
    uint32_t count;
    CHECK(r->LocateViews(r->session,&locate,&state,2,&count,views));
    const XrViewStateFlags valid = XR_VIEW_STATE_POSITION_VALID_BIT | XR_VIEW_STATE_ORIENTATION_VALID_BIT;
    if (count!=2 || (state.viewStateFlags & valid)!=valid) return true;
    XrSpaceLocation head = {XR_TYPE_SPACE_LOCATION};
    CHECK(r->LocateSpace(r->head,r->origin,out->time,&head));
    if ((head.locationFlags & 3)!=3) return true;
    out->head = pose(head.pose);
    out->focused = focused;
    if (focused && !ax_input(r,out)) return false;
    if (out->focused) ax_locate_hands(r,out);
    for (int i=0;i<2;i++) {
        AXTarget *eye = &r->targets[i];
        uint32_t index;
        CHECK(r->AcquireSwapchainImage(eye->chain,NULL,&index));
        XrSwapchainImageWaitInfo wait = {XR_TYPE_SWAPCHAIN_IMAGE_WAIT_INFO,NULL,XR_INFINITE_DURATION};
        CHECK(r->WaitSwapchainImage(eye->chain,&wait));
        eye->waited = true;
        if (index>=eye->count) return fail(r,"Invalid runtime image index",index);
        eye->layer.pose = views[i].pose;
        eye->layer.fov = views[i].fov;
        XrFovf fov = views[i].fov;
        XrExtent2Di size = eye->layer.subImage.imageRect.extent;
        AXEye *target = i ? &out->right : &out->left;
        *target = (AXEye){pose(views[i].pose),fov.angleLeft,fov.angleRight,fov.angleDown,fov.angleUp,
                          size.width,size.height,(uintptr_t)eye->images[index].image,r->rgba};
    }
    out->visible = true;
    return true;
}

bool ax_end(AXRuntime *r, bool submit) {
    if (!r->begun) return true;
    bool ok = true;
    XrCompositionLayerProjectionView views[2];
    for (int i=0;i<2;i++) {
        AXTarget *eye = &r->targets[i];
        views[i] = eye->layer;
        if (!eye->waited) { submit=false; continue; }
        eye->waited=false;
        XrResult status = r->ReleaseSwapchainImage(eye->chain,NULL);
        if (XR_FAILED(status)) ok=fail(r,"xrReleaseSwapchainImage",status);
    }
    XrCompositionLayerProjection layer = {XR_TYPE_COMPOSITION_LAYER_PROJECTION,NULL,0,r->origin,2,views};
    const XrCompositionLayerBaseHeader *layers[] = {(const XrCompositionLayerBaseHeader *)&layer};
    XrFrameEndInfo info = {XR_TYPE_FRAME_END_INFO,NULL,r->frame.predictedDisplayTime,
                           XR_ENVIRONMENT_BLEND_MODE_OPAQUE,submit && ok ? 1u : 0u,layers};
    r->begun=false;
    CHECK(r->EndFrame(r->session,&info));
    return ok;
}

void ax_close(AXRuntime *r) {
    if (!r) return;
    if (r->begun) ax_end(r,false);
    ax_stop_hands(r);
    for (int i=0;i<2;i++) {
        for (int j=0;j<2;j++) if (r->poses[i][j]) r->DestroySpace(r->poses[i][j]);
        if (r->targets[i].chain) r->DestroySwapchain(r->targets[i].chain);
        free(r->targets[i].images);
    }
    if (r->head) r->DestroySpace(r->head);
    if (r->origin) r->DestroySpace(r->origin);
    if (r->session) r->DestroySession(r->session);
    if (r->actions) r->DestroyActionSet(r->actions);
    if (r->instance && r->DestroyInstance) r->DestroyInstance(r->instance);
#ifdef __ANDROID__
    JNIEnv *env = NULL;
    if (r->activity && (*r->vm)->GetEnv(r->vm,(void **)&env,JNI_VERSION_1_6)==JNI_OK)
        (*env)->DeleteGlobalRef(env,r->activity);
    if (r->library) dlclose(r->library);
#else
    if (r->library) FreeLibrary(r->library);
#endif
    free(r);
}
