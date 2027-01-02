#ifdef __ANDROID__

#include "CAndroid.h"
#include <android/input.h>
#include <android/keycodes.h>
#include <android/native_activity.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

typedef struct {
    int code;
    float minimum, maximum, flat;
} MotionRange;

typedef struct {
    AdaNativeGamepadState state;
    MotionRange left_x, left_y, right_x, right_y, left_trigger, right_trigger;
    uint32_t hat_buttons;
    bool connected;
} AndroidGamepad;

// The NativeActivity looper owns both queue reads and Swift frame callbacks.
static AndroidGamepad gamepads[ADA_GAMEPAD_MAX_COUNT];
static int64_t next_scan_ms;
static int32_t last_unrecognized_device = INT32_MIN;

static AdaNativeGamepadState transitions[ADA_ANDROID_GAMEPAD_TRANSITION_CAPACITY];
static uint64_t next_transition;
static uint64_t first_transition;

static bool has_source(int sources, int source) {
    return (sources & source) == source;
}

static int64_t monotonic_ms(void) {
    struct timespec time;
    if (clock_gettime(CLOCK_MONOTONIC, &time) != 0) return 0;
    return (int64_t)time.tv_sec * 1000 + time.tv_nsec / 1000000;
}

static AndroidGamepad *find_gamepad(int id) {
    for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT; ++index) {
        if (gamepads[index].connected && gamepads[index].state.id == id) return &gamepads[index];
    }
    return NULL;
}

typedef struct {
    jmethodID range, minimum, maximum, flat;
} RangeMethods;

static MotionRange motion_range(JNIEnv *env, jobject device, const RangeMethods *methods, int axis) {
    MotionRange result = {.code = -1};
    if ((*env)->ExceptionCheck(env)) return result;
    jobject range = (*env)->CallObjectMethod(env, device, methods->range, axis, AINPUT_SOURCE_JOYSTICK);
    if (!range) return result;
    result.minimum = (*env)->CallFloatMethod(env, range, methods->minimum);
    if (!(*env)->ExceptionCheck(env)) result.maximum = (*env)->CallFloatMethod(env, range, methods->maximum);
    if (!(*env)->ExceptionCheck(env)) result.flat = (*env)->CallFloatMethod(env, range, methods->flat);
    (*env)->DeleteLocalRef(env, range);
    if (result.minimum < result.maximum) result.code = axis;
    return result;
}

static void configure_gamepad(JNIEnv *env, AndroidGamepad *pad, jobject device, const RangeMethods *methods) {
    pad->left_x = motion_range(env, device, methods, AMOTION_EVENT_AXIS_X);
    pad->left_y = motion_range(env, device, methods, AMOTION_EVENT_AXIS_Y);
    pad->right_x = motion_range(env, device, methods, AMOTION_EVENT_AXIS_Z);
    pad->right_y = motion_range(env, device, methods, AMOTION_EVENT_AXIS_RZ);
    if (pad->right_x.code < 0 || pad->right_y.code < 0) {
        pad->right_x = motion_range(env, device, methods, AMOTION_EVENT_AXIS_RX);
        pad->right_y = motion_range(env, device, methods, AMOTION_EVENT_AXIS_RY);
    }
    pad->left_trigger = motion_range(env, device, methods, AMOTION_EVENT_AXIS_LTRIGGER);
    if (pad->left_trigger.code < 0) pad->left_trigger = motion_range(env, device, methods, AMOTION_EVENT_AXIS_BRAKE);
    pad->right_trigger = motion_range(env, device, methods, AMOTION_EVENT_AXIS_RTRIGGER);
    if (pad->right_trigger.code < 0) pad->right_trigger = motion_range(env, device, methods, AMOTION_EVENT_AXIS_GAS);
}

static AndroidGamepad *add_gamepad(JNIEnv *env, jobject device, jmethodID get_name, const RangeMethods *methods, int id) {
    for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT; ++index) {
        AndroidGamepad *pad = &gamepads[index];
        if (pad->connected) continue;
        *pad = (AndroidGamepad){.connected = true, .state = {.id = id, .name = "Android Gamepad"}};
        jstring name = (*env)->CallObjectMethod(env, device, get_name);
        if (name) {
            const char *text = (*env)->GetStringUTFChars(env, name, NULL);
            if (text) {
                snprintf(pad->state.name, sizeof(pad->state.name), "%s", text);
                (*env)->ReleaseStringUTFChars(env, name, text);
            }
            (*env)->DeleteLocalRef(env, name);
        }
        configure_gamepad(env, pad, device, methods);
        return pad;
    }
    return NULL;
}

static void scan_gamepads(void) {
    ANativeActivity *activity = ada_android_activity();
    if (!activity) return;
    JNIEnv *env = activity->env;
    if ((*env)->PushLocalFrame(env, 16) < 0) {
        (*env)->ExceptionClear(env);
        return;
    }

    jclass input = (*env)->FindClass(env, "android/view/InputDevice");
    if (!input) goto cleanup;
    jclass range = (*env)->FindClass(env, "android/view/InputDevice$MotionRange");
    if (!range) goto cleanup;
    jmethodID get_ids = (*env)->GetStaticMethodID(env, input, "getDeviceIds", "()[I");
    if (!get_ids) goto cleanup;
    jmethodID get_device = (*env)->GetStaticMethodID(env, input, "getDevice", "(I)Landroid/view/InputDevice;");
    if (!get_device) goto cleanup;
    jmethodID get_sources = (*env)->GetMethodID(env, input, "getSources", "()I");
    if (!get_sources) goto cleanup;
    jmethodID get_name = (*env)->GetMethodID(env, input, "getName", "()Ljava/lang/String;");
    if (!get_name) goto cleanup;
    RangeMethods methods;
    methods.range = (*env)->GetMethodID(env, input, "getMotionRange", "(II)Landroid/view/InputDevice$MotionRange;");
    if (!methods.range) goto cleanup;
    methods.minimum = (*env)->GetMethodID(env, range, "getMin", "()F");
    if (!methods.minimum) goto cleanup;
    methods.maximum = (*env)->GetMethodID(env, range, "getMax", "()F");
    if (!methods.maximum) goto cleanup;
    methods.flat = (*env)->GetMethodID(env, range, "getFlat", "()F");
    if (!methods.flat) goto cleanup;

    jintArray ids = (*env)->CallStaticObjectMethod(env, input, get_ids);
    if (!ids) goto cleanup;
    jint found[256];
    jsize count = (*env)->GetArrayLength(env, ids);
    if (count > (jsize)(sizeof(found) / sizeof(found[0]))) goto cleanup;
    (*env)->GetIntArrayRegion(env, ids, 0, count, found);
    if ((*env)->ExceptionCheck(env)) goto cleanup;

    for (size_t slot = 0; slot < ADA_GAMEPAD_MAX_COUNT; ++slot) {
        if (!gamepads[slot].connected) continue;
        bool present = false;
        for (jsize index = 0; index < count; ++index) {
            if (found[index] == gamepads[slot].state.id) {
                present = true;
                break;
            }
        }
        if (!present) gamepads[slot].connected = false;
    }
    for (jsize index = 0; index < count; ++index) {
        int id = found[index];
        if (find_gamepad(id)) continue;
        jobject device = (*env)->CallStaticObjectMethod(env, input, get_device, id);
        if ((*env)->ExceptionCheck(env)) goto cleanup;
        if (!device) continue;
        int sources = (*env)->CallIntMethod(env, device, get_sources);
        if (!(*env)->ExceptionCheck(env) &&
            (has_source(sources, AINPUT_SOURCE_GAMEPAD) || has_source(sources, AINPUT_SOURCE_JOYSTICK))) {
            AndroidGamepad *pad = add_gamepad(env, device, get_name, &methods, id);
            if (pad && (*env)->ExceptionCheck(env)) pad->connected = false;
        }
        (*env)->DeleteLocalRef(env, device);
        if ((*env)->ExceptionCheck(env)) goto cleanup;
    }

cleanup:
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    (*env)->PopLocalFrame(env, NULL);
}

static void refresh_gamepads(void) {
    int64_t now = monotonic_ms();
    if (now < next_scan_ms) return;
    scan_gamepads();
    next_scan_ms = now + 500;
}

void ada_android_gamepads_reset(bool remove_devices) {
    if (remove_devices) {
        memset(gamepads, 0, sizeof(gamepads));
    } else {
        for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT; ++index) {
            AndroidGamepad *pad = &gamepads[index];
            pad->state.buttons = pad->hat_buttons = 0;
            pad->state.left_x = pad->state.left_y = pad->state.right_x = pad->state.right_y = 0;
            pad->state.left_trigger = pad->state.right_trigger = 0;
        }
    }
    next_scan_ms = 0;
    last_unrecognized_device = INT32_MIN;
    first_transition = next_transition;
}

// Read a bounded history independently for each game world. The current snapshot
// still restores correct held state after suspension or a stalled frame.
uint64_t ada_android_gamepads_sequence(void) {
    return ada_android_is_main_thread() ? next_transition : 0;
}

size_t ada_android_gamepads_transitions(uint64_t *cursor, AdaNativeGamepadState *states, size_t capacity) {
    if (!ada_android_is_main_thread() || !ada_android_activity()) return 0;
    if (*cursor < first_transition || *cursor > next_transition) *cursor = first_transition;
    size_t count = 0;
    while (*cursor < next_transition && count < capacity) {
        states[count++] = transitions[(*cursor)++ % ADA_ANDROID_GAMEPAD_TRANSITION_CAPACITY];
    }
    return count;
}

static AdaNativeGamepadState normalized_state(const AndroidGamepad *pad) {
    AdaNativeGamepadState state = pad->state;
    state.buttons |= pad->hat_buttons;
    if (pad->left_trigger.code < 0 && (state.buttons & ADA_GAMEPAD_LEFT_TRIGGER)) state.left_trigger = 1;
    if (pad->right_trigger.code < 0 && (state.buttons & ADA_GAMEPAD_RIGHT_TRIGGER)) state.right_trigger = 1;
    if (state.left_trigger >= 0.5f) state.buttons |= ADA_GAMEPAD_LEFT_TRIGGER;
    if (state.right_trigger >= 0.5f) state.buttons |= ADA_GAMEPAD_RIGHT_TRIGGER;
    return state;
}

size_t ada_android_gamepads_poll(AdaNativeGamepadState *states, size_t capacity) {
    if (!ada_android_is_main_thread() || !ada_android_activity()) return 0;
    refresh_gamepads();
    size_t count = 0;
    for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT && count < capacity; ++index) {
        const AndroidGamepad *pad = &gamepads[index];
        if (!pad->connected) continue;
        states[count++] = normalized_state(pad);
    }
    return count;
}

static uint32_t button_for_key(int code) {
    switch (code) {
        case AKEYCODE_BUTTON_A: return ADA_GAMEPAD_A;
        case AKEYCODE_BUTTON_B: return ADA_GAMEPAD_B;
        case AKEYCODE_BUTTON_X: return ADA_GAMEPAD_X;
        case AKEYCODE_BUTTON_Y: return ADA_GAMEPAD_Y;
        case AKEYCODE_BUTTON_L1: return ADA_GAMEPAD_LEFT_SHOULDER;
        case AKEYCODE_BUTTON_R1: return ADA_GAMEPAD_RIGHT_SHOULDER;
        case AKEYCODE_BUTTON_L2: return ADA_GAMEPAD_LEFT_TRIGGER;
        case AKEYCODE_BUTTON_R2: return ADA_GAMEPAD_RIGHT_TRIGGER;
        case AKEYCODE_BUTTON_THUMBL: return ADA_GAMEPAD_LEFT_STICK;
        case AKEYCODE_BUTTON_THUMBR: return ADA_GAMEPAD_RIGHT_STICK;
        case AKEYCODE_DPAD_UP: return ADA_GAMEPAD_UP;
        case AKEYCODE_DPAD_DOWN: return ADA_GAMEPAD_DOWN;
        case AKEYCODE_DPAD_LEFT: return ADA_GAMEPAD_LEFT;
        case AKEYCODE_DPAD_RIGHT: return ADA_GAMEPAD_RIGHT;
        case AKEYCODE_BUTTON_START: return ADA_GAMEPAD_START;
        case AKEYCODE_BUTTON_SELECT: return ADA_GAMEPAD_SELECT;
        default: return 0;
    }
}

static float stick(const AInputEvent *event, MotionRange range) {
    if (range.code < 0) return 0;
    float value = AMotionEvent_getAxisValue(event, range.code, 0);
    if (value >= -range.flat && value <= range.flat) return 0;
    if (value >= range.maximum) return 1;
    if (value <= range.minimum) return -1;
    float extent = value >= 0 ? range.maximum : -range.minimum;
    return extent > 0 ? value / extent : 0;
}

static float trigger(const AInputEvent *event, MotionRange range) {
    if (range.code < 0) return 0;
    float value = AMotionEvent_getAxisValue(event, range.code, 0);
    if (value <= range.minimum) return 0;
    if (value >= range.maximum) return 1;
    return (value - range.minimum) / (range.maximum - range.minimum);
}

static bool capture_gamepad(AInputEvent *event) {
    int source = AInputEvent_getSource(event);
    int type = AInputEvent_getType(event);
    bool joystick = has_source(source, AINPUT_SOURCE_JOYSTICK);
    uint32_t button = 0;
    if (type == AINPUT_EVENT_TYPE_KEY) {
        if (!has_source(source, AINPUT_SOURCE_GAMEPAD) && !has_source(source, AINPUT_SOURCE_DPAD)) return false;
        button = button_for_key(AKeyEvent_getKeyCode(event));
        if (!button) return false;
    } else if (type != AINPUT_EVENT_TYPE_MOTION || !joystick) {
        return false;
    }

    int id = AInputEvent_getDeviceId(event);
    AndroidGamepad *pad = find_gamepad(id);
    if (!pad && (id != last_unrecognized_device || monotonic_ms() >= next_scan_ms)) {
        // Handle the first event from a new pad even between periodic scans.
        next_scan_ms = 0;
        refresh_gamepads();
        pad = find_gamepad(id);
        if (!pad) last_unrecognized_device = id;
    }
    if (!pad) {
        // D-pad-only keyboards and remotes retain their normal input path.
        return joystick || has_source(source, AINPUT_SOURCE_GAMEPAD);
    }
    uint32_t previous_buttons = normalized_state(pad).buttons;
    if (type == AINPUT_EVENT_TYPE_KEY) {
        int action = AKeyEvent_getAction(event);
        if (action == AKEY_EVENT_ACTION_DOWN) pad->state.buttons |= button;
        if (action == AKEY_EVENT_ACTION_UP) pad->state.buttons &= ~button;
    } else if ((AMotionEvent_getAction(event) & AMOTION_EVENT_ACTION_MASK) == AMOTION_EVENT_ACTION_MOVE) {
        pad->state.left_x = stick(event, pad->left_x);
        pad->state.left_y = -stick(event, pad->left_y);
        pad->state.right_x = stick(event, pad->right_x);
        pad->state.right_y = -stick(event, pad->right_y);
        pad->state.left_trigger = trigger(event, pad->left_trigger);
        pad->state.right_trigger = trigger(event, pad->right_trigger);
        float x = AMotionEvent_getAxisValue(event, AMOTION_EVENT_AXIS_HAT_X, 0);
        float y = AMotionEvent_getAxisValue(event, AMOTION_EVENT_AXIS_HAT_Y, 0);
        pad->hat_buttons = (x <= -0.5f ? ADA_GAMEPAD_LEFT : x >= 0.5f ? ADA_GAMEPAD_RIGHT : 0)
                         | (y <= -0.5f ? ADA_GAMEPAD_UP : y >= 0.5f ? ADA_GAMEPAD_DOWN : 0);
    }
    AdaNativeGamepadState current = normalized_state(pad);
    if (current.buttons != previous_buttons) {
        transitions[next_transition++ % ADA_ANDROID_GAMEPAD_TRANSITION_CAPACITY] = current;
        if (next_transition - first_transition > ADA_ANDROID_GAMEPAD_TRANSITION_CAPACITY) ++first_transition;
    }
    return true;
}

int32_t __real_AInputQueue_getEvent(AInputQueue *queue, AInputEvent **event);

// Mado and the native fallback still own their input queues. Intercept just the
// gamepad events at the existing read, leaving pre-dispatch and delivery alone for other events.
int32_t __wrap_AInputQueue_getEvent(AInputQueue *queue, AInputEvent **event) {
    for (;;) {
        int32_t status = __real_AInputQueue_getEvent(queue, event);
        if (status < 0 || !*event || !ada_android_activity()
            || !ada_android_is_main_thread() || !capture_gamepad(*event)) return status;
        AInputQueue_finishEvent(queue, *event, 1);
        *event = NULL;
    }
}

#endif
