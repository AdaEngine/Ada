// Optional external CLI for System Probe. Build outside the source ZIP.
#define _CRT_SECURE_NO_WARNINGS
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <fcntl.h>
#include <io.h>
static void delay(int ms) { Sleep(ms); }
#else
#include <unistd.h>
static void delay(int ms) { usleep(ms * 1000); }
#endif

static int delayed_marker(void) {
    delay(1800);
    FILE *marker = fopen("unexpected-descendant.txt", "wb");
    if (marker) fclose(marker);
    return 0;
}

static int hold(const char *executable) {
#ifdef _WIN32
    (void)executable;
    STARTUPINFOW start = {0};
    start.cb = sizeof(start);
    PROCESS_INFORMATION process;
    WCHAR path[32768], command[] = L"probe --delayed";
    if (!GetModuleFileNameW(NULL, path, 32768) ||
        !CreateProcessW(path, command, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &start, &process)) return 3;
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
#else
    pid_t pid = fork();
    if (pid < 0) return 3;
    if (pid == 0) {
        execl(executable, executable, "--delayed", (char *)NULL);
        _exit(4);
    }
#endif
    fputs("holding", stdout);
    fflush(stdout);
    delay(30000);
    return 0;
}

static int run(int argc, char **argv) {
    if (argc < 2) return 2;
    if (!strcmp(argv[1], "--describe")) {
        for (int i = 2; i < argc; ++i) printf("[%s]", argv[i]);
        fputs("diagnostic", stderr);
        return 7;
    }
    if (!strcmp(argv[1], "--hold")) return hold(argv[0]);
    if (!strcmp(argv[1], "--delayed")) return delayed_marker();
    if (!strcmp(argv[1], "--timeout")) { delay(30000); return 0; }
    if (!strcmp(argv[1], "--echo")) {
        int c;
        while ((c = getchar()) != EOF) putchar(c);
        return fflush(stdout) == 0 ? 0 : 1;
    }
    if (!strcmp(argv[1], "--both")) {
        for (int i = 0; i < 65536; i++) { fputc('a', stdout); fputc('b', stderr); }
        return 0;
    }
    return 2;
}

#ifdef _WIN32
int wmain(int argc, wchar_t **wide) {
    if (argc > 64) return 2;
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
    char *args[64] = {0};
    int result = 2;
    for (int i = 0; i < argc; ++i) {
        int n = WideCharToMultiByte(CP_UTF8, 0, wide[i], -1, NULL, 0, NULL, NULL);
        if (!n || !(args[i] = malloc(n))) goto done;
        WideCharToMultiByte(CP_UTF8, 0, wide[i], -1, args[i], n, NULL, NULL);
    }
    result = run(argc, args);
done:
    for (int i = 0; i < argc; ++i) free(args[i]);
    return result;
}
#else
int main(int argc, char **argv) { return run(argc, argv); }
#endif
