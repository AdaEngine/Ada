#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <xinput.h>

#include "CGamepad.h"
#include <stdlib.h>
#include <string.h>

struct AdaGamepadReader {
    ULONGLONG probe_after[XUSER_MAX_COUNT];
};

AdaGamepadReader *ada_gamepad_create(void) {
    return calloc(1, sizeof(AdaGamepadReader));
}

void ada_gamepad_destroy(AdaGamepadReader *reader) {
    free(reader);
}

static float stick_value(SHORT value) {
    return value / (value < 0 ? 32768.0f : 32767.0f);
}

static const struct {
    WORD xinput;
    AdaGamepadButton ada;
} button_map[] = {
    {XINPUT_GAMEPAD_A, ADA_GAMEPAD_A},
    {XINPUT_GAMEPAD_B, ADA_GAMEPAD_B},
    {XINPUT_GAMEPAD_X, ADA_GAMEPAD_X},
    {XINPUT_GAMEPAD_Y, ADA_GAMEPAD_Y},
    {XINPUT_GAMEPAD_LEFT_SHOULDER, ADA_GAMEPAD_LEFT_SHOULDER},
    {XINPUT_GAMEPAD_RIGHT_SHOULDER, ADA_GAMEPAD_RIGHT_SHOULDER},
    {XINPUT_GAMEPAD_LEFT_THUMB, ADA_GAMEPAD_LEFT_STICK},
    {XINPUT_GAMEPAD_RIGHT_THUMB, ADA_GAMEPAD_RIGHT_STICK},
    {XINPUT_GAMEPAD_DPAD_UP, ADA_GAMEPAD_UP},
    {XINPUT_GAMEPAD_DPAD_DOWN, ADA_GAMEPAD_DOWN},
    {XINPUT_GAMEPAD_DPAD_LEFT, ADA_GAMEPAD_LEFT},
    {XINPUT_GAMEPAD_DPAD_RIGHT, ADA_GAMEPAD_RIGHT},
    {XINPUT_GAMEPAD_START, ADA_GAMEPAD_START},
    {XINPUT_GAMEPAD_BACK, ADA_GAMEPAD_SELECT}
};

size_t ada_gamepad_poll(AdaGamepadReader *reader, AdaNativeGamepadState *states, size_t capacity) {
    if (!reader) return 0;
    ULONGLONG now = GetTickCount64();
    size_t count = 0;
    for (DWORD slot = 0; slot < XUSER_MAX_COUNT && count < capacity; ++slot) {
        if (now < reader->probe_after[slot]) continue;
        XINPUT_STATE input;
        if (XInputGetState(slot, &input) != ERROR_SUCCESS) {
            reader->probe_after[slot] = now + 500;
            continue;
        }

        // Connected slots are sampled every frame. Probe unused slots twice a second.
        reader->probe_after[slot] = 0;
        XINPUT_GAMEPAD pad = input.Gamepad;
        AdaNativeGamepadState state = {
            .id = (int32_t)slot,
            .name = "XInput Controller",
            .left_x = stick_value(pad.sThumbLX),
            .left_y = stick_value(pad.sThumbLY),
            .right_x = stick_value(pad.sThumbRX),
            .right_y = stick_value(pad.sThumbRY),
            .left_trigger = pad.bLeftTrigger / 255.0f,
            .right_trigger = pad.bRightTrigger / 255.0f
        };
        for (size_t i = 0; i < sizeof(button_map) / sizeof(button_map[0]); ++i) {
            if (pad.wButtons & button_map[i].xinput) state.buttons |= button_map[i].ada;
        }
        if (state.left_trigger >= 0.5f) state.buttons |= ADA_GAMEPAD_LEFT_TRIGGER;
        if (state.right_trigger >= 0.5f) state.buttons |= ADA_GAMEPAD_RIGHT_TRIGGER;
        states[count++] = state;
    }
    return count;
}

#endif
