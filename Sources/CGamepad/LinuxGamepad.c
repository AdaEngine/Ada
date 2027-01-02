#if defined(__linux__) && !defined(__ANDROID__)

#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif

#include "CGamepad.h"

#include <dirent.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define INPUT_DIR "/dev/input/"
#define BITS_PER_WORD (sizeof(unsigned long) * 8)
#define BIT_WORDS(last_bit) ((last_bit) / BITS_PER_WORD + 1)

typedef struct {
    int fd;
    struct stat identity;
    bool labeled_xy;
    char path[sizeof(INPUT_DIR) + 32];
    AdaNativeGamepadState state;
    unsigned long axes[BIT_WORDS(ABS_MAX)];
} EvdevGamepad;

struct AdaGamepadReader {
    EvdevGamepad devices[ADA_GAMEPAD_MAX_COUNT];
    int32_t next_id;
    int64_t next_scan_ms;
};

static const struct {
    unsigned code;
    AdaGamepadButton button;
} button_map[] = {
    {BTN_SOUTH, ADA_GAMEPAD_A},
    {BTN_EAST, ADA_GAMEPAD_B},
    {BTN_TL, ADA_GAMEPAD_LEFT_SHOULDER},
    {BTN_TR, ADA_GAMEPAD_RIGHT_SHOULDER},
    {BTN_TL2, ADA_GAMEPAD_LEFT_TRIGGER},
    {BTN_TR2, ADA_GAMEPAD_RIGHT_TRIGGER},
    {BTN_THUMBL, ADA_GAMEPAD_LEFT_STICK},
    {BTN_THUMBR, ADA_GAMEPAD_RIGHT_STICK},
    {BTN_DPAD_UP, ADA_GAMEPAD_UP},
    {BTN_DPAD_DOWN, ADA_GAMEPAD_DOWN},
    {BTN_DPAD_LEFT, ADA_GAMEPAD_LEFT},
    {BTN_DPAD_RIGHT, ADA_GAMEPAD_RIGHT},
    {BTN_START, ADA_GAMEPAD_START},
    {BTN_SELECT, ADA_GAMEPAD_SELECT}
};

static bool has_bit(const unsigned long *bits, unsigned bit) {
    return (bits[bit / BITS_PER_WORD] & (1UL << (bit % BITS_PER_WORD))) != 0;
}

static int64_t monotonic_ms(void) {
    struct timespec time;
    if (clock_gettime(CLOCK_MONOTONIC, &time) != 0) return 0;
    return (int64_t)time.tv_sec * 1000 + time.tv_nsec / 1000000;
}

static void close_device(EvdevGamepad *pad) {
    if (pad->fd >= 0) close(pad->fd);
    pad->fd = -1;
}

AdaGamepadReader *ada_gamepad_create(void) {
    AdaGamepadReader *reader = calloc(1, sizeof(*reader));
    if (reader) {
        for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT; ++index) reader->devices[index].fd = -1;
    }
    return reader;
}

void ada_gamepad_destroy(AdaGamepadReader *reader) {
    if (!reader) return;
    for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT; ++index) close_device(&reader->devices[index]);
    free(reader);
}

// xpad uses the historical BTN_X/BTN_Y labels, which are aliases for BTN_NORTH/BTN_WEST.
static bool uses_labeled_xy(const char *event_name) {
    char path[96];
    int length = snprintf(path, sizeof(path), "/sys/class/input/%s/device/device/driver", event_name);
    if (length <= 0 || (size_t)length >= sizeof(path)) return false;
    char target[256];
    ssize_t size = readlink(path, target, sizeof(target) - 1);
    if (size < 0 || (size_t)size >= sizeof(target) - 1) return false;
    target[size] = '\0';
    const char *separator = strrchr(target, '/');
    return strcmp(separator ? separator + 1 : target, "xpad") == 0;
}

static void add_device(AdaGamepadReader *reader, const char *path, const char *event_name) {
    EvdevGamepad *slot = NULL;
    for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT; ++index) {
        EvdevGamepad *pad = &reader->devices[index];
        if (pad->fd >= 0 && strcmp(pad->path, path) == 0) return;
        if (!slot && pad->fd < 0) slot = pad;
    }
    if (!slot) return;

    int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return;
    EvdevGamepad pad = {.fd = fd};
    unsigned long keys[BIT_WORDS(KEY_MAX)] = {0};
    if (fstat(fd, &pad.identity) != 0 || !S_ISCHR(pad.identity.st_mode)
        || ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keys)), keys) < 0
        || !has_bit(keys, BTN_GAMEPAD)) {
        close(fd);
        return;
    }
    (void)ioctl(fd, EVIOCGBIT(EV_ABS, sizeof(pad.axes)), pad.axes);
    if (ioctl(fd, EVIOCGNAME(sizeof(pad.state.name)), pad.state.name) <= 0) {
        memcpy(pad.state.name, "Linux Gamepad", sizeof("Linux Gamepad"));
    }
    pad.state.name[sizeof(pad.state.name) - 1] = '\0';
    pad.labeled_xy = uses_labeled_xy(event_name);
    snprintf(pad.path, sizeof(pad.path), "%s", path);
    pad.state.id = reader->next_id;
    reader->next_id = reader->next_id == INT32_MAX ? 0 : reader->next_id + 1;
    *slot = pad;
}

static void discover_devices(AdaGamepadReader *reader) {
    for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT; ++index) {
        EvdevGamepad *pad = &reader->devices[index];
        struct stat identity;
        if (pad->fd >= 0 && (stat(pad->path, &identity) != 0
                            || identity.st_dev != pad->identity.st_dev || identity.st_ino != pad->identity.st_ino)) {
            close_device(pad);
        }
    }

    DIR *input = opendir(INPUT_DIR);
    if (!input) return;
    struct dirent *entry;
    for (unsigned scanned = 0; scanned < 1024 && (entry = readdir(input)); ++scanned) {
        const char *name = entry->d_name;
        if (strncmp(name, "event", 5) != 0 || name[5] == '\0'
            || name[5 + strspn(name + 5, "0123456789")] != '\0') continue;
        char path[sizeof(reader->devices[0].path)];
        int length = snprintf(path, sizeof(path), "%s%s", INPUT_DIR, name);
        if (length > 0 && (size_t)length < sizeof(path)) add_device(reader, path, name);
    }
    closedir(input);
}

static bool read_axis(const EvdevGamepad *pad, unsigned code, struct input_absinfo *axis) {
    return has_bit(pad->axes, code) && ioctl(pad->fd, EVIOCGABS(code), axis) == 0;
}

static float stick(const EvdevGamepad *pad, unsigned code) {
    struct input_absinfo axis;
    if (!read_axis(pad, code, &axis) || axis.maximum <= axis.minimum) return 0;
    double center = axis.minimum < 0 && axis.maximum > 0
        ? 0 : ((double)axis.minimum + axis.maximum + 1) / 2;
    double value = axis.value - center;
    double range = value >= 0 ? axis.maximum - center : center - axis.minimum;
    if (range <= 0 || (value >= -(double)axis.flat && value <= axis.flat)) return 0;
    return value >= range ? 1 : value <= -range ? -1 : (float)(value / range);
}

static float trigger(const EvdevGamepad *pad, unsigned code, unsigned alternate, bool pressed) {
    struct input_absinfo axis;
    if ((!read_axis(pad, code, &axis) && (alternate == code || !read_axis(pad, alternate, &axis))) || axis.maximum <= axis.minimum) {
        return pressed ? 1 : 0;
    }
    if (axis.value <= axis.minimum) return 0;
    if (axis.value >= axis.maximum) return 1;
    return (float)(((double)axis.value - axis.minimum) / ((double)axis.maximum - axis.minimum));
}

static bool sample_device(EvdevGamepad *pad) {
    unsigned long keys[BIT_WORDS(KEY_MAX)] = {0};
    if (ioctl(pad->fd, EVIOCGKEY(sizeof(keys)), keys) < 0) return false;

    AdaNativeGamepadState *state = &pad->state;
    state->buttons = 0;
    for (size_t index = 0; index < sizeof(button_map) / sizeof(button_map[0]); ++index) {
        if (has_bit(keys, button_map[index].code)) state->buttons |= button_map[index].button;
    }
    if (has_bit(keys, pad->labeled_xy ? BTN_X : BTN_WEST)) state->buttons |= ADA_GAMEPAD_X;
    if (has_bit(keys, pad->labeled_xy ? BTN_Y : BTN_NORTH)) state->buttons |= ADA_GAMEPAD_Y;
    if (trigger(pad, ABS_HAT1Y, ABS_HAT1Y, false) >= 0.5f) state->buttons |= ADA_GAMEPAD_LEFT_SHOULDER;
    if (trigger(pad, ABS_HAT1X, ABS_HAT1X, false) >= 0.5f) state->buttons |= ADA_GAMEPAD_RIGHT_SHOULDER;
    struct input_absinfo hat;
    if (read_axis(pad, ABS_HAT0X, &hat)) {
        if (hat.value < 0) state->buttons |= ADA_GAMEPAD_LEFT;
        if (hat.value > 0) state->buttons |= ADA_GAMEPAD_RIGHT;
    }
    if (read_axis(pad, ABS_HAT0Y, &hat)) {
        if (hat.value < 0) state->buttons |= ADA_GAMEPAD_UP;
        if (hat.value > 0) state->buttons |= ADA_GAMEPAD_DOWN;
    }

    state->left_x = stick(pad, ABS_X);
    state->left_y = -stick(pad, ABS_Y);
    state->right_x = stick(pad, ABS_RX);
    state->right_y = -stick(pad, ABS_RY);
    state->left_trigger = trigger(pad, ABS_Z, ABS_HAT2Y, (state->buttons & ADA_GAMEPAD_LEFT_TRIGGER) != 0);
    state->right_trigger = trigger(pad, ABS_RZ, ABS_HAT2X, (state->buttons & ADA_GAMEPAD_RIGHT_TRIGGER) != 0);
    if (state->left_trigger >= 0.5f) state->buttons |= ADA_GAMEPAD_LEFT_TRIGGER;
    if (state->right_trigger >= 0.5f) state->buttons |= ADA_GAMEPAD_RIGHT_TRIGGER;
    return true;
}

size_t ada_gamepad_poll(AdaGamepadReader *reader, AdaNativeGamepadState *states, size_t capacity) {
    if (!reader) return 0;
    int64_t now = monotonic_ms();
    if (now >= reader->next_scan_ms) {
        discover_devices(reader);
        reader->next_scan_ms = now + 500;
    }
    size_t count = 0;
    for (size_t index = 0; index < ADA_GAMEPAD_MAX_COUNT && count < capacity; ++index) {
        EvdevGamepad *pad = &reader->devices[index];
        if (pad->fd < 0) continue;
        if (sample_device(pad)) {
            states[count++] = pad->state;
        } else {
            close_device(pad);
        }
    }
    return count;
}

#endif
