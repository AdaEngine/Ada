#include "AdaNativeExtension.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>

static void check(int success, const char *message) {
    if (!success) {
        fprintf(stderr, "%s\n", message);
        exit(1);
    }
}

static void status(AdaLoadedExtension *plugin, const char *method, const char *name, const char *expected) {
    AdaExtensionValueV1 argument = {0};
    AdaExtensionValueV1 result = {0};
    uint8_t bytes[40];
    argument.type = ADA_EXTENSION_STRING;
    argument.bytes = (const uint8_t *)name;
    argument.byte_count = (uint32_t)strlen(name);
    check(ada_extension_invoke(plugin, method, &argument, 1, &result, bytes, sizeof(bytes)) == 0 &&
          result.type == ADA_EXTENSION_STRING && result.byte_count == strlen(expected) &&
          memcmp(bytes, expected, result.byte_count) == 0, expected);
}

static int value(HMODULE library, const char *name) {
    FARPROC pointer = GetProcAddress(library, name);
    int (*function)(void);
    check(pointer != NULL, name);
    memcpy(&function, &pointer, sizeof(function));
    return function();
}

int wmain(int argc, wchar_t **argv) {
    check(argc == 3, "expected Steam fixture and adapter paths");
    check(ada_extension_load_dependency((const uint16_t *)argv[1]), "load the pinned fixture");
    HMODULE valve = GetModuleHandleW(L"steam_api64.dll");
    check(valve != NULL, "fixture is process resident");
    check(SetEnvironmentVariableW(L"ADA_NATIVE_STEAM_APP_ID", L"73"), "set expected App ID");
    int32_t failure = 0;
    AdaLoadedExtension *plugin = ada_extension_open((const uint16_t *)argv[2], "adaengine.steamworks", 1, &failure);
    check(plugin != NULL, "negotiate the native extension ABI");
    AdaExtensionValueV1 available = {0};
    check(ada_extension_invoke(plugin, "isAvailable", NULL, 0, &available, NULL, 0) == 0 &&
          available.type == ADA_EXTENSION_BOOL && available.integer == 1, "available");
    status(plugin, "achievementStatus", "FIRST_CRYSTALS", "idle");
    status(plugin, "unlockAchievement", "FIRST_CRYSTALS", "pending");
    status(plugin, "achievementStatus", "FIRST_CRYSTALS", "pending");
    ada_extension_tick(plugin);
    status(plugin, "achievementStatus", "FIRST_CRYSTALS", "pending");
    ada_extension_tick(plugin);
    status(plugin, "achievementStatus", "FIRST_CRYSTALS", "confirmed");
    status(plugin, "unlockAchievement", "FIRST_CRYSTALS", "confirmed");
    status(plugin, "unlockAchievement", "UNKNOWN", "pending");
    ada_extension_tick(plugin);
    status(plugin, "achievementStatus", "UNKNOWN", "failed");
    check(value(valve, "AdaFixtureStores") == 1, "only one Steam store");
    ada_extension_close(plugin);
    check(value(valve, "AdaFixtureClosures") == 1, "one Steam shutdown");
    puts("verified native Steamworks lifecycle");
    return 0;
}
