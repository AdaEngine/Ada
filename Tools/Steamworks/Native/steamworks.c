#define ADA_EXTENSION_BUILD 1
#include "AdaNativeExtension.h"
#include <stdbool.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <windows.h>

enum { MAX_NAME = 127, MAX_ACHIEVEMENTS = 4096, CALLBACK_LIMIT = 256, STORE_TIMEOUT_MS = 15000 };

typedef enum Status {
    IDLE, QUEUED, STORING, CONFIRMED, UNAVAILABLE, FAILED
} Status;

typedef struct Achievement {
    char name[MAX_NAME + 1];
    Status status;
} Achievement;

typedef struct Callback {
    int32_t user;
    int32_t code;
    void *payload;
    int32_t size;
} Callback;

typedef struct SteamFunctions {
    int32_t (*initialize)(void *);
    void (*shutdown)(void);
    int32_t (*get_pipe)(void);
    void *(*user_stats)(void);
    void *(*utils)(void);
    uint32_t (*app_id)(void *);
    bool (*set_achievement)(void *, const char *);
    bool (*store_stats)(void *);
    void (*initialize_dispatch)(void);
    void (*run_frame)(int32_t);
    bool (*next_callback)(int32_t, Callback *);
    void (*free_callback)(int32_t);
    void (*release_thread_memory)(void);
} SteamFunctions;

typedef struct Session {
    SteamFunctions steam;
    void *stats;
    int32_t pipe;
    uint32_t app_id;
    Achievement *achievements;
    size_t count;
    size_t capacity;
    uint64_t deadline;
    bool active;
    bool awaiting_late_result;
} Session;

_Static_assert(sizeof(Callback) == 24, "Steamworks Win64 callback ABI");

static bool lookup(HMODULE library, const char *name, void *target) {
    FARPROC pointer = GetProcAddress(library, name);
    if (!pointer) return false;
    memcpy(target, &pointer, sizeof(pointer));
    return true;
}

static bool resolve(SteamFunctions *api, HMODULE library) {
    return lookup(library, "SteamAPI_InitFlat", &api->initialize) &&
        lookup(library, "SteamAPI_Shutdown", &api->shutdown) &&
        lookup(library, "SteamAPI_GetHSteamPipe", &api->get_pipe) &&
        lookup(library, "SteamAPI_SteamUserStats_v013", &api->user_stats) &&
        lookup(library, "SteamAPI_SteamUtils_v010", &api->utils) &&
        lookup(library, "SteamAPI_ISteamUtils_GetAppID", &api->app_id) &&
        lookup(library, "SteamAPI_ISteamUserStats_SetAchievement", &api->set_achievement) &&
        lookup(library, "SteamAPI_ISteamUserStats_StoreStats", &api->store_stats) &&
        lookup(library, "SteamAPI_ManualDispatch_Init", &api->initialize_dispatch) &&
        lookup(library, "SteamAPI_ManualDispatch_RunFrame", &api->run_frame) &&
        lookup(library, "SteamAPI_ManualDispatch_GetNextCallback", &api->next_callback) &&
        lookup(library, "SteamAPI_ManualDispatch_FreeLastCallback", &api->free_callback) &&
        lookup(library, "SteamAPI_ReleaseCurrentThreadMemory", &api->release_thread_memory);
}

static uint32_t expected_app_id(void) {
    wchar_t text[11];
    DWORD length = GetEnvironmentVariableW(L"ADA_NATIVE_STEAM_APP_ID", text, 11);
    if (!length || length >= 11) return 0;
    for (DWORD i = 0; i < length; ++i) {
        if (text[i] < L'0' || text[i] > L'9') return 0;
    }
    errno = 0;
    unsigned long value = wcstoul(text, NULL, 10);
    return errno == ERANGE ? 0 : (uint32_t)value;
}

static bool activate(Session *session) {
    /* The native host preloads the checked, pinned private dependency by absolute path. */
    HMODULE library = GetModuleHandleW(L"steam_api64.dll");
    session->app_id = expected_app_id();
    if (!session->app_id || !library || !resolve(&session->steam, library) ||
        session->steam.initialize(NULL) != 0) {
        return false;
    }
    session->stats = session->steam.user_stats();
    void *utils = session->steam.utils();
    session->pipe = session->steam.get_pipe();
    if (!session->stats || !utils || session->pipe <= 0 || session->steam.app_id(utils) != session->app_id) {
        session->steam.shutdown();
        return false;
    }
    session->steam.initialize_dispatch();
    return true;
}

static void replace_status(Session *session, Status from, Status to) {
    for (size_t i = 0; i < session->count; ++i) {
        if (session->achievements[i].status == from) session->achievements[i].status = to;
    }
}

static void receive_result(Session *session, const Callback *callback) {
    if (callback->code != 1102 || !callback->payload || callback->size < 12) return;
    uint64_t game;
    int32_t result;
    memcpy(&game, callback->payload, sizeof(game));
    if (game != session->app_id) return;
    if (session->awaiting_late_result) {
        session->awaiting_late_result = false;
    } else if (session->deadline) {
        memcpy(&result, (const uint8_t *)callback->payload + sizeof(game), sizeof(result));
        replace_status(session, STORING, result == 1 ? CONFIRMED : FAILED);
        if (result != 1) fprintf(stderr, "Steamworks could not store achievements (Steam result %d).\n", result);
        session->deadline = 0;
    }
}

static void tick(void *context) {
    Session *session = context;
    if (!session->active) return;
    session->steam.run_frame(session->pipe);
    for (int i = 0; i < CALLBACK_LIMIT; ++i) {
        Callback callback;
        if (!session->steam.next_callback(session->pipe, &callback)) break;
        receive_result(session, &callback);
        session->steam.free_callback(session->pipe);
    }
    uint64_t now = GetTickCount64();
    if (session->deadline && now >= session->deadline) {
        replace_status(session, STORING, FAILED);
        replace_status(session, QUEUED, FAILED);
        session->deadline = 0;
        session->awaiting_late_result = true;
        fputs("Steamworks timed out storing achievements. Check the Steam client connection.\n", stderr);
    }
    if (!session->deadline && !session->awaiting_late_result) {
        bool has_updates = false;
        size_t rejected = 0;
        for (size_t i = 0; i < session->count; ++i) {
            Achievement *item = &session->achievements[i];
            if (item->status != QUEUED) continue;
            bool accepted = session->steam.set_achievement(session->stats, item->name);
            item->status = accepted ? STORING : FAILED;
            has_updates |= accepted;
            if (!accepted) rejected++;
        }
        if (rejected) fprintf(stderr, "Steamworks refused %zu achievement requests. Check the published API names.\n", rejected);
        if (has_updates) {
            if (session->steam.store_stats(session->stats)) {
                session->deadline = now + STORE_TIMEOUT_MS;
            } else {
                replace_status(session, STORING, FAILED);
                fputs("Steamworks rejected StoreStats. Check your Steam client and published achievement setup.\n", stderr);
            }
        }
    }
    session->steam.release_thread_memory();
}

static Achievement *find(Session *session, const AdaExtensionValueV1 *name) {
    for (size_t i = 0; i < session->count; ++i) {
        Achievement *item = &session->achievements[i];
        if (strlen(item->name) == name->byte_count && memcmp(item->name, name->bytes, name->byte_count) == 0) return item;
    }
    return NULL;
}

static Achievement *insert(Session *session, const AdaExtensionValueV1 *name) {
    if (session->count == MAX_ACHIEVEMENTS) return NULL;
    if (session->count == session->capacity) {
        size_t capacity = session->capacity ? session->capacity * 2 : 16;
        Achievement *entries = realloc(session->achievements, capacity * sizeof(Achievement));
        if (!entries) return NULL;
        session->achievements = entries;
        session->capacity = capacity;
    }
    Achievement *item = &session->achievements[session->count++];
    memcpy(item->name, name->bytes, name->byte_count);
    item->name[name->byte_count] = '\0';
    item->status = IDLE;
    return item;
}

static const char *state_name(Status status) {
    switch (status) {
        case IDLE: return "idle";
        case QUEUED:
        case STORING: return "pending";
        case CONFIRMED: return "confirmed";
        case UNAVAILABLE: return "unavailable";
        case FAILED: return "failed";
    }
    return "failed";
}

static Status achievement_status(Session *session, bool request, const AdaExtensionValueV1 *name) {
    if (!session->active) return UNAVAILABLE;
    if (!name->bytes || !name->byte_count || name->byte_count > MAX_NAME ||
        memchr(name->bytes, 0, name->byte_count)) return FAILED;
    Achievement *item = find(session, name);
    if (!request) return item ? item->status : IDLE;
    if (item && (item->status == QUEUED || item->status == STORING || item->status == CONFIRMED)) {
        return item->status;
    }
    if (!item) item = insert(session, name);
    if (!item) return FAILED;
    item->status = session->awaiting_late_result ? FAILED : QUEUED;
    return item->status;
}

static int32_t invoke(void *context, const char *method, const AdaExtensionValueV1 *arguments, uint32_t count,
                      AdaExtensionValueV1 *result, uint8_t *buffer, uint32_t capacity) {
    Session *session = context;
    if (strcmp(method, "isAvailable") == 0 && count == 0) {
        *result = (AdaExtensionValueV1){.type = ADA_EXTENSION_BOOL, .integer = session->active};
        return 0;
    }
    bool request = strcmp(method, "unlockAchievement") == 0;
    if ((!request && strcmp(method, "achievementStatus") != 0) ||
        count != 1 || arguments[0].type != ADA_EXTENSION_STRING) return 1;
    const char *text = state_name(achievement_status(session, request, &arguments[0]));
    uint32_t size = (uint32_t)strlen(text);
    if (!buffer || size > capacity) return 1;
    memcpy(buffer, text, size);
    *result = (AdaExtensionValueV1){.type = ADA_EXTENSION_STRING, .byte_count = size};
    return 0;
}

static void end_session(void *context) {
    Session *session = context;
    if (session->active) session->steam.shutdown();
    free(session->achievements);
    free(session);
}

int32_t ada_plugin_init_v1(AdaExtensionV1 *extension) {
    if (!extension || extension->struct_size < sizeof(*extension)) return 1;
    Session *session = calloc(1, sizeof(Session));
    if (!session) return 1;
    session->active = activate(session);
    fputs(session->active ? "Steamworks is available.\n" :
          "Steamworks is unavailable. Check the Steam client, game access, and configured App ID.\n", stderr);
    *extension = (AdaExtensionV1){
        .struct_size = sizeof(*extension), .abi_version = ADA_EXTENSION_ABI_V1,
        .package_id = "adaengine.steamworks", .api_revision = 1, .context = session,
        .invoke = invoke, .shutdown = end_session, .tick = tick
    };
    return 0;
}
