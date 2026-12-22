#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

static volatile LONG editor_process_id;
static const wchar_t installer_command[] =
    L"powershell.exe -NoLogo -NoProfile -NonInteractive -EncodedCommand "
#include "adastudio-install-command.h"
    ;

static BOOL WINAPI handle_interrupt(DWORD event) {
    if (event != CTRL_C_EVENT && event != CTRL_BREAK_EVENT) {
        return FALSE;
    }
    DWORD process_id = (DWORD)InterlockedCompareExchange(&editor_process_id, 0, 0);
    if (process_id == 0) {
        return FALSE;
    }
    // Let the default handler stop a launch that was interrupted before the
    // editor joined the console. After that, let the editor cancel gracefully.
    DWORD probe;
    DWORD capacity = GetConsoleProcessList(&probe, 1);
    if (capacity <= 1) {
        return FALSE;
    }
    DWORD *processes = malloc(capacity * sizeof(*processes));
    if (processes == NULL) {
        return FALSE;
    }
    DWORD count = GetConsoleProcessList(processes, capacity);
    BOOL attached = FALSE;
    for (DWORD index = 0; count <= capacity && index < count; ++index) {
        if (processes[index] == process_id) {
            attached = TRUE;
            break;
        }
    }
    free(processes);
    return attached;
}

static int report_error(DWORD error) {
    fprintf(stderr, "adastudio: cannot run AdaEditor.exe (Windows error %lu).\n", (unsigned long)error);
    return 4;
}

static DWORD editor_path(wchar_t *path, DWORD capacity) {
    DWORD length = GetModuleFileNameW(NULL, path, capacity);
    if (length == 0 || length == capacity) {
        return GetLastError();
    }
    const wchar_t filename[] = L"AdaEditor.exe";
    DWORD attributes = GetFileAttributesW(path);
    if (attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
        HANDLE launcher = CreateFileW(path, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
        if (launcher == INVALID_HANDLE_VALUE) {
            return GetLastError();
        }
        length = GetFinalPathNameByHandleW(launcher, path, capacity, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
        DWORD error = length == 0 ? GetLastError() : ERROR_SUCCESS;
        CloseHandle(launcher);
        if (error != ERROR_SUCCESS || length >= capacity) {
            return error != ERROR_SUCCESS ? error : ERROR_INSUFFICIENT_BUFFER;
        }
        // The editor and SwiftPM resources use ordinary DOS/UNC paths when they fit.
        if (length + ARRAYSIZE(filename) < MAX_PATH) {
            if (wcsncmp(path, L"\\\\?\\UNC\\", 8) == 0) {
                memmove(path + 2, path + 8, (length - 7) * sizeof(*path));
                path[0] = path[1] = L'\\';
            } else if (wcsncmp(path, L"\\\\?\\", 4) == 0 && path[5] == L':') {
                memmove(path, path + 4, (length - 3) * sizeof(*path));
            }
        }
    }
    wchar_t *separator = wcsrchr(path, L'\\');
    if (separator == NULL || ARRAYSIZE(filename) > capacity - (size_t)(separator + 1 - path)) {
        return ERROR_BAD_PATHNAME;
    }
    memcpy(separator + 1, filename, sizeof(filename));
    return ERROR_SUCCESS;
}

static DWORD start_editor(const wchar_t *editor, wchar_t *command, STARTUPINFOEXW *startup, HANDLE job, PROCESS_INFORMATION *child) {
    SIZE_T bytes = 0;
    InitializeProcThreadAttributeList(NULL, 1, 0, &bytes);
    startup->lpAttributeList = malloc(bytes);
    if (startup->lpAttributeList == NULL) {
        return ERROR_NOT_ENOUGH_MEMORY;
    }
    DWORD error = ERROR_SUCCESS;
    if (InitializeProcThreadAttributeList(startup->lpAttributeList, 1, 0, &bytes)) {
        if (!UpdateProcThreadAttribute(startup->lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_JOB_LIST, &job, sizeof(job), NULL, NULL) ||
            !CreateProcessW(editor, command, NULL, NULL, TRUE, EXTENDED_STARTUPINFO_PRESENT, NULL, NULL, &startup->StartupInfo, child)) {
            error = GetLastError();
        }
        DeleteProcThreadAttributeList(startup->lpAttributeList);
    } else {
        error = GetLastError();
    }
    free(startup->lpAttributeList);
    return error;
}

static DWORD installer_path(wchar_t *path, DWORD capacity) {
    UINT length = GetSystemDirectoryW(path, capacity);
    if (length == 0) {
        return GetLastError();
    }
    const wchar_t suffix[] = L"\\WindowsPowerShell\\v1.0\\powershell.exe";
    if (length >= capacity || ARRAYSIZE(suffix) > capacity - length) {
        return ERROR_FILENAME_EXCED_RANGE;
    }
    memcpy(path + length, suffix, sizeof(suffix));
    return ERROR_SUCCESS;
}

static BOOL install_arguments(int argc, wchar_t **argv) {
    if (argc < 3) {
        return FALSE;
    }
    const wchar_t *destination = NULL;
    const wchar_t *format = NULL;
    for (int index = 3; index < argc; index += 2) {
        if (index + 1 == argc || argv[index + 1][0] == L'\0' || wcsncmp(argv[index + 1], L"--", 2) == 0) {
            return FALSE;
        }
        if (wcscmp(argv[index], L"--destination") == 0 && destination == NULL) {
            destination = argv[index + 1];
        } else if (wcscmp(argv[index], L"--format") == 0 && format == NULL &&
                   (wcscmp(argv[index + 1], L"json") == 0 || wcscmp(argv[index + 1], L"text") == 0)) {
            format = argv[index + 1];
        } else {
            return FALSE;
        }
    }
    return SetEnvironmentVariableW(L"ADA_STUDIO_INSTALL_TAG", argv[2]) &&
           SetEnvironmentVariableW(L"ADA_STUDIO_INSTALL_DESTINATION", destination != NULL ? destination : L"") &&
           SetEnvironmentVariableW(L"ADA_STUDIO_INSTALL_JSON", format != NULL && wcscmp(format, L"json") == 0 ? L"1" : L"0");
}

static DWORD installed_editor_path(wchar_t *path, DWORD capacity) {
    wchar_t root[32768];
    DWORD length = GetEnvironmentVariableW(L"LOCALAPPDATA", root, ARRAYSIZE(root));
    if (length == 0 || length >= ARRAYSIZE(root)) {
        return ERROR_PATH_NOT_FOUND;
    }
    wchar_t pattern[32768];
    if (swprintf_s(pattern, ARRAYSIZE(pattern), L"%ls\\Programs\\AdaStudio\\AdaStudio-*-windows-x86_64", root) < 0) {
        return ERROR_FILENAME_EXCED_RANGE;
    }
    WIN32_FIND_DATAW entry;
    HANDLE search = FindFirstFileW(pattern, &entry);
    if (search == INVALID_HANDLE_VALUE) {
        return GetLastError();
    }
    DWORD result = ERROR_FILE_NOT_FOUND;
    FILETIME newest = { 0 };
    do {
        if ((entry.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
            (entry.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
            CompareFileTime(&entry.ftCreationTime, &newest) < 0) {
            continue;
        }
        wchar_t candidate[32768];
        if (swprintf_s(candidate, ARRAYSIZE(candidate), L"%ls\\Programs\\AdaStudio\\%ls\\AdaEditor.exe", root, entry.cFileName) < 0) {
            continue;
        }
        DWORD attributes = GetFileAttributesW(candidate);
        if (attributes != INVALID_FILE_ATTRIBUTES && (attributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) == 0 &&
            wcscpy_s(path, capacity, candidate) == 0) {
            newest = entry.ftCreationTime;
            result = ERROR_SUCCESS;
        }
    } while (FindNextFileW(search, &entry));
    FindClose(search);
    return result;
}

int wmain(int argc, wchar_t **argv) {
    BOOL installing = argc > 1 && wcscmp(argv[1], L"install") == 0;
    if (installing && !install_arguments(argc, argv)) {
        fputs("Usage: adastudio install <latest|tag> [--destination <directory>] [--format text|json]\n", stderr);
        return 2;
    }
    wchar_t editor[32768];
    DWORD error = installing ? installer_path(editor, ARRAYSIZE(editor)) : editor_path(editor, ARRAYSIZE(editor));
    if (!installing && error == ERROR_SUCCESS && GetFileAttributesW(editor) == INVALID_FILE_ATTRIBUTES) {
        error = installed_editor_path(editor, ARRAYSIZE(editor));
        if (error != ERROR_SUCCESS) {
            fputs("Run 'adastudio install latest' to install Ada Studio.\n", stderr);
        }
    }
    if (error != ERROR_SUCCESS) {
        return report_error(error);
    }

    // Supply the image path separately so the original argv[0] selects CLI mode
    // and Windows can pass the original Unicode arguments without re-quoting.
    if (!SetConsoleCtrlHandler(handle_interrupt, TRUE)) {
        return report_error(GetLastError());
    }
    wchar_t *command = _wcsdup(installing ? installer_command : GetCommandLineW());
    if (command == NULL) {
        return report_error(ERROR_NOT_ENOUGH_MEMORY);
    }
    HANDLE job = CreateJobObjectW(NULL, NULL);
    if (job == NULL) {
        error = GetLastError();
        free(command);
        return report_error(error);
    }
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = { 0 };
    // End the CLI if the caller kills the launcher. A project window started by
    // the CLI must be able to outlive the command that opened it.
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK;
    if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof(limits))) {
        error = GetLastError();
    }

    STARTUPINFOEXW startup = { .StartupInfo = { .cb = sizeof(startup), .dwFlags = STARTF_USESTDHANDLES } };
    const DWORD standard_handles[] = { STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE };
    HANDLE *child_handles[] = { &startup.StartupInfo.hStdInput, &startup.StartupInfo.hStdOutput, &startup.StartupInfo.hStdError };
    for (size_t index = 0; error == ERROR_SUCCESS && index < ARRAYSIZE(standard_handles); ++index) {
        HANDLE handle = GetStdHandle(standard_handles[index]);
        if (handle != NULL && handle != INVALID_HANDLE_VALUE &&
            !DuplicateHandle(GetCurrentProcess(), handle, GetCurrentProcess(), child_handles[index], 0, TRUE, DUPLICATE_SAME_ACCESS)) {
            error = GetLastError();
        }
    }

    PROCESS_INFORMATION child;
    if (error == ERROR_SUCCESS) {
        error = start_editor(editor, command, &startup, job, &child);
        if (error == ERROR_SUCCESS) {
            InterlockedExchange(&editor_process_id, (LONG)child.dwProcessId);
        }
    }
    free(command);
    for (size_t index = 0; index < ARRAYSIZE(child_handles); ++index) {
        if (*child_handles[index] != NULL) {
            CloseHandle(*child_handles[index]);
        }
    }
    if (error != ERROR_SUCCESS) {
        CloseHandle(job);
        return report_error(error);
    }

    CloseHandle(child.hThread);
    DWORD exit_code = 4;
    if (WaitForSingleObject(child.hProcess, INFINITE) != WAIT_OBJECT_0 || !GetExitCodeProcess(child.hProcess, &exit_code)) {
        error = GetLastError();
    }
    CloseHandle(child.hProcess);
    CloseHandle(job);
    return error == ERROR_SUCCESS ? (int)exit_code : report_error(error);
}
#else
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    char launcher[PATH_MAX];
    char editor[PATH_MAX];
    uint32_t length = sizeof(launcher);
    if (_NSGetExecutablePath(launcher, &length) != 0) {
        fputs("adastudio: launcher path is too long.\n", stderr);
        return 4;
    }
    if (realpath(launcher, editor) == NULL) {
        perror("adastudio: cannot resolve the launcher path");
        return 4;
    }
    char *filename = strrchr(editor, '/') + 1;
    size_t capacity = sizeof(editor) - (filename - editor);
    // The PATH wrapper may already have supplied the internal CLI marker.
    int first = argc > 1 && strcmp(argv[1], "--ada-studio-cli") == 0 ? 2 : 1;
    int installing = argc > first && strcmp(argv[first], "install") == 0;
    const char *target = installing ? "adastudio-install" : ADA_STUDIO_EXECUTABLE;
    if (strlen(target) >= capacity) {
        fputs("adastudio: editor path is too long.\n", stderr);
        return 4;
    }
    memcpy(filename, target, strlen(target) + 1);
    if (installing && first == 2) {
        ++argv;
        --argc;
    }

    // Preserve the CLI entry point and let exec preserve signals and exit status.
    argv[0] = "adastudio";
    execv(editor, argv);
    if (installing) {
        for (int i = 1; i + 1 < argc; ++i) {
            if (strcmp(argv[i], "--format") == 0 && strcmp(argv[i + 1], "json") == 0) {
                puts("{\"ok\":false,\"command\":\"install\",\"error\":\"Cannot run adastudio-install. Use the portable release installer.\"}");
                return 4;
            }
        }
    }
    perror(installing ? "adastudio: cannot run adastudio-install, use the portable release installer" : "adastudio: cannot run Ada Studio");
    return 4;
}
#endif
