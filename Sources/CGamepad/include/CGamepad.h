#ifndef ADA_C_GAMEPAD_H
#define ADA_C_GAMEPAD_H

#include <stddef.h>
#include <stdint.h>

typedef enum {
    ADA_GAMEPAD_A = 1 << 0,
    ADA_GAMEPAD_B = 1 << 1,
    ADA_GAMEPAD_X = 1 << 2,
    ADA_GAMEPAD_Y = 1 << 3,
    ADA_GAMEPAD_LEFT_SHOULDER = 1 << 4,
    ADA_GAMEPAD_RIGHT_SHOULDER = 1 << 5,
    ADA_GAMEPAD_LEFT_TRIGGER = 1 << 6,
    ADA_GAMEPAD_RIGHT_TRIGGER = 1 << 7,
    ADA_GAMEPAD_LEFT_STICK = 1 << 8,
    ADA_GAMEPAD_RIGHT_STICK = 1 << 9,
    ADA_GAMEPAD_UP = 1 << 10,
    ADA_GAMEPAD_DOWN = 1 << 11,
    ADA_GAMEPAD_LEFT = 1 << 12,
    ADA_GAMEPAD_RIGHT = 1 << 13,
    ADA_GAMEPAD_START = 1 << 14,
    ADA_GAMEPAD_SELECT = 1 << 15
} AdaGamepadButton;

enum { ADA_GAMEPAD_MAX_COUNT = 64 };

typedef struct {
    int32_t id;
    char name[128];
    uint32_t buttons;
    float left_x, left_y, right_x, right_y, left_trigger, right_trigger;
} AdaNativeGamepadState;

typedef struct AdaGamepadReader AdaGamepadReader;

AdaGamepadReader *ada_gamepad_create(void);
void ada_gamepad_destroy(AdaGamepadReader *reader);
size_t ada_gamepad_poll(AdaGamepadReader *reader, AdaNativeGamepadState *states, size_t capacity);

#endif
