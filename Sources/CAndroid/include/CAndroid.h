#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#if defined(__ANDROID__)
#include <CGamepad.h>
// Gamepad state is sampled and reset on the NativeActivity main looper.
enum { ADA_ANDROID_GAMEPAD_TRANSITION_CAPACITY = 256 };
size_t ada_android_gamepads_poll(AdaNativeGamepadState *states, size_t capacity);
uint64_t ada_android_gamepads_sequence(void);
size_t ada_android_gamepads_transitions(uint64_t *cursor, AdaNativeGamepadState *states, size_t capacity);
void ada_android_gamepads_reset(bool remove_devices);
#endif
// Activity callbacks and Swift custom MainActor jobs share Android's main looper.
void ada_android_enqueue_job(void *job);
bool ada_android_is_main_thread(void);
void ada_android_finish(void);
void ada_android_finish_game(void);
bool ada_android_open_url(const char *url);
bool ada_android_has_surface(void);
int32_t ada_android_width(void);
int32_t ada_android_height(void);
float ada_android_scale(void);
const char *ada_android_files_path(void);
// Main-looper access only. Returns a UTF-8 installed APK library directory.
bool ada_android_native_library_directory(char *destination, size_t capacity);
// acquire returns a retained ANativeWindow, released by the render surface owner.
void *ada_android_acquire_window(void);
void ada_android_retain_window(void *window);
void ada_android_release_window(void *window);
void ada_android_log(const char *message);

// Borrowed NativeActivity; main-looper access only, invalidated on destruction.
void *ada_android_activity(void);
// Main-looper access only. Immersive hosts provide their own compositor clock.
void ada_android_use_external_frames(void);
bool ada_android_is_resumed(void);
uint64_t ada_android_activity_generation(void);
