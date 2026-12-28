#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <windows.h>

typedef struct Callback {
    int32_t user;
    int32_t code;
    void *payload;
    int32_t size;
} Callback;

typedef struct Stored {
    uint64_t game;
    int32_t result;
} Stored;

static int stores;
static int closed;
static bool pending;
static Stored result = {73, 1};

__declspec(dllexport) int SteamAPI_InitFlat(void *message) {
    (void)message;
    return GetEnvironmentVariableW(L"ADA_TEST_STEAM_UNAVAILABLE", NULL, 0) ? 1 : 0;
}
__declspec(dllexport) void SteamAPI_Shutdown(void) { closed++; }
__declspec(dllexport) int32_t SteamAPI_GetHSteamPipe(void) { return 1; }
__declspec(dllexport) void *SteamAPI_SteamUserStats_v013(void) { return &stores; }
__declspec(dllexport) void *SteamAPI_SteamUtils_v010(void) { return &stores; }
__declspec(dllexport) uint32_t SteamAPI_ISteamUtils_GetAppID(void *utils) { return utils ? 73 : 0; }
__declspec(dllexport) bool SteamAPI_ISteamUserStats_SetAchievement(void *stats, const char *name) {
    return stats && strcmp(name, "UNKNOWN") != 0;
}
__declspec(dllexport) bool SteamAPI_ISteamUserStats_StoreStats(void *stats) {
    if (!stats) return false;
    stores++;
    pending = true;
    return true;
}
__declspec(dllexport) void SteamAPI_ManualDispatch_Init(void) {}
__declspec(dllexport) void SteamAPI_ManualDispatch_RunFrame(int32_t pipe) { (void)pipe; }
__declspec(dllexport) bool SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, Callback *callback) {
    if (!pending || pipe != 1) return false;
    pending = false;
    *callback = (Callback){0, 1102, &result, sizeof(result)};
    return true;
}
__declspec(dllexport) void SteamAPI_ManualDispatch_FreeLastCallback(int32_t pipe) { (void)pipe; }
__declspec(dllexport) void SteamAPI_ReleaseCurrentThreadMemory(void) {}
__declspec(dllexport) int AdaFixtureStores(void) { return stores; }
__declspec(dllexport) int AdaFixtureClosures(void) { return closed; }
