#ifndef _WIN32
#define _GNU_SOURCE
#include "CStudioSystem.h"
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

// Preserve OS stdin/out/err only. Never invoke a shell or resolve a program through PATH.
int ada_child_launch(int verified, const char *path, const char *directory,
                     const uint8_t *arguments, size_t count, int studio_helper, ada_child *child) {
    if (verified < 0 || !path || path[0] != '/' || !directory || directory[0] != '/' ||
        count > 262208 || (count && (!arguments || arguments[count-1]))) return ADA_OS_DENIED;
    char *argv[66] = { (char *)path };
    size_t index = 1;
    for (size_t i = 0; i < count; i++) {
        if (!i || !arguments[i-1]) {
            if (index >= 65) return ADA_OS_LIMIT;
            argv[index++] = (char *)arguments+i;
        }
    }
    char *environment[] = { "LANG=C.UTF-8", NULL, NULL };
#ifdef __linux__
    // The pinned descriptor must still name this running Studio image.
    // 0 is an approved program, 1 re-enters Studio, 2 is the SwiftPM sibling.
    if (studio_helper == 1) {
        struct stat loaded, target;
        if (stat("/proc/self/exe", &loaded) || fstat(verified, &target) ||
            loaded.st_dev != target.st_dev || loaded.st_ino != target.st_ino) return ADA_OS_DENIED;
    }
    char search[16384];
    const char *path_variable = studio_helper ? getenv("LD_LIBRARY_PATH") : NULL;
    if (path_variable && *path_variable) {
        if (strlen(path_variable) + sizeof("LD_LIBRARY_PATH=") > sizeof(search)) return ADA_OS_LIMIT;
        memcpy(search, "LD_LIBRARY_PATH=", sizeof("LD_LIBRARY_PATH=") - 1);
        memcpy(search + sizeof("LD_LIBRARY_PATH=") - 1, path_variable, strlen(path_variable) + 1);
        environment[1] = search;
    }
#else
    (void)studio_helper;
#endif
    int pipes[3][2] = {{-1,-1},{-1,-1},{-1,-1}};
    int err = ADA_OS_IO;
    pid_t pid;
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attributes;
    if (posix_spawn_file_actions_init(&actions)) return ADA_OS_IO;
    if (posix_spawnattr_init(&attributes)) {
        posix_spawn_file_actions_destroy(&actions);
        return ADA_OS_IO;
    }
    for (int i = 0; i < 3; i++) {
#ifdef __APPLE__
        if (pipe(pipes[i])) goto cleanup;
        for (int j = 0; j < 2; j++) if (fcntl(pipes[i][j], F_SETFD, FD_CLOEXEC)) goto cleanup;
        if (i == 0 && fcntl(pipes[i][1], F_SETNOSIGPIPE, 1)) goto cleanup;
#else
        if (pipe2(pipes[i], O_CLOEXEC)) goto cleanup;
#endif
        if (pipes[i][0] < 3 || pipes[i][1] < 3 ||
            posix_spawn_file_actions_adddup2(&actions, pipes[i][i == 0 ? 0 : 1], i)) goto cleanup;
    }
    if (posix_spawn_file_actions_addchdir_np(&actions, directory) || posix_spawnattr_setpgroup(&attributes, 0)) goto cleanup;
    // Do not leak the Swift executor thread's blocked signal mask.
    sigset_t empty;
    sigemptyset(&empty);
    if (posix_spawnattr_setsigmask(&attributes, &empty)) goto cleanup;
    short flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK;
#ifdef __APPLE__
    flags |= POSIX_SPAWN_CLOEXEC_DEFAULT;
    // Match the still-open, reviewed vnode immediately before spawning.
    struct stat expected, actual;
    if (fstat(verified, &expected) || lstat(path, &actual) ||
        expected.st_dev != actual.st_dev || expected.st_ino != actual.st_ino) goto cleanup;
    const char *executable = path;
#else
    // Execute the reviewed inode even if its directory entry is subsequently exchanged.
    if (posix_spawn_file_actions_adddup2(&actions, verified, 3) ||
        posix_spawn_file_actions_addclosefrom_np(&actions, 4)) goto cleanup;
    const char *executable = "/proc/self/fd/3";
#endif
    if (posix_spawnattr_setflags(&attributes, flags) ||
        posix_spawn(&pid, executable, &actions, &attributes, argv, environment)) goto cleanup;
    child->pid = pid;
    child->input = pipes[0][1]; pipes[0][1] = -1;
    child->output = pipes[1][0]; pipes[1][0] = -1;
    child->error = pipes[2][0]; pipes[2][0] = -1;
    err = ADA_OS_OK;
cleanup:
    for (int i = 0; i < 3; i++) for (int j = 0; j < 2; j++) if (pipes[i][j] >= 0) close(pipes[i][j]);
    posix_spawnattr_destroy(&attributes);
    posix_spawn_file_actions_destroy(&actions);
    return err;
}

int ada_child_write(int fd, const uint8_t *bytes, uint32_t length) {
#ifndef __APPLE__
    sigset_t mask, old;
    sigemptyset(&mask);
    sigaddset(&mask, SIGPIPE);
    if (pthread_sigmask(SIG_BLOCK, &mask, &old)) return ADA_OS_IO;
#endif
    int err = ADA_OS_OK;
    while (length) {
        ssize_t n = write(fd, bytes, length);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { err = ADA_OS_CLOSED; break; }
        bytes += n;
        length -= (uint32_t)n;
    }
#ifndef __APPLE__
    if (!sigismember(&old, SIGPIPE)) {
        struct timespec zero = {0,0};
        sigtimedwait(&mask, NULL, &zero);
    }
    pthread_sigmask(SIG_SETMASK, &old, NULL);
#endif
    return err;
}

int ada_child_read(int fd, uint8_t *bytes, uint32_t capacity, uint32_t *count) {
    ssize_t n;
    do { n = read(fd, bytes, capacity); } while (n < 0 && errno == EINTR);
    if (n < 0) return ADA_OS_IO;
    *count = (uint32_t)n;
    return ADA_OS_OK;
}

// Keep the unreaped leader as an identity until its group has been signalled.
void ada_child_wait(int pid) {
    siginfo_t info;
    while (waitid(P_PID, (id_t)pid, &info, WEXITED | WNOWAIT) && errno == EINTR) {}
}
void ada_child_stop(int pid) { if (pid > 0) kill(-pid, SIGKILL); }
int ada_child_reap(int pid) {
    int status;
    int result;
    do { result = waitpid(pid, &status, 0); } while (result < 0 && errno == EINTR);
    if (result != pid) return -1;
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}
#endif
