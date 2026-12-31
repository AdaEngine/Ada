#ifndef ADA_STUDIO_SYSTEM_H
#define ADA_STUDIO_SYSTEM_H

#include <stdint.h>
#include <stddef.h>
#include "AdaStudioNative.h"

#ifdef __cplusplus
extern "C" {
#endif

enum {
    ADA_OS_OK = 0, ADA_OS_DENIED = 1, ADA_OS_MISSING = 2, ADA_OS_EXISTS = 3,
    ADA_OS_IO = 4, ADA_OS_LIMIT = 5, ADA_OS_CANCELLED = 6, ADA_OS_TIMEOUT = 7,
    ADA_OS_UNSUPPORTED = 8, ADA_OS_PROTOCOL = 9, ADA_OS_CLOSED = 10
};

typedef struct ada_file ada_file;
typedef struct { uint64_t size; int64_t modified; int32_t directory; } ada_file_info;

int ada_fs_info(const char *root, const char *path, ada_file_info *info);
int ada_fs_mkdir(const char *root, const char *path);
int ada_fs_list(const char *root, const char *path, uint32_t cursor, uint32_t limit,
                char *names, size_t capacity, uint32_t *count, int *more);
int ada_fs_read(const char *root, const char *path, uint64_t offset, ada_file **file);
int ada_fs_next(ada_file *file, uint8_t *bytes, uint32_t length, uint32_t *read_count);
int ada_fs_stage(const char *root, const char *path, const char *temporary, ada_file **file);
int ada_fs_append(ada_file *file, const uint8_t *bytes, uint32_t length);
int ada_fs_commit(ada_file *file, const char *root, const char *path, int replace);
void ada_fs_close(ada_file *file);
int ada_fs_move(const char *root, const char *path, const char *destination);
int ada_fs_remove(const char *root, const char *path);

/* Each connection has one serial I/O owner. Only cancel can run concurrently. */
typedef struct ada_net ada_net;
enum {
    ADA_NET_STREAM, ADA_NET_TLS, ADA_NET_UDP, ADA_NET_LISTEN, ADA_NET_BIND,
    ADA_NET_AGAIN = 20, ADA_NET_ACCEPTED = 21
};
ada_net *ada_net_create(void);
int ada_net_open(ada_net *connection, const char *host, uint16_t port, int mode);
int ada_net_receive(ada_net *connection, uint8_t *bytes, uint32_t capacity, uint32_t *count);
int ada_net_send(ada_net *connection, const uint8_t *bytes, uint32_t count);
void ada_net_cancel(ada_net *connection);
void ada_net_destroy(ada_net *connection);

#if defined(__linux__) || defined(_WIN32)
/* Called only in the Studio helper process, after signed inventory verification. */
typedef struct ada_library ada_library;
ada_library *ada_library_create(void);
int ada_library_load(ada_library *library, const char *path, uint32_t expected_functions);
int ada_library_match(ada_library *library, uint32_t index, const char *id, const char *signature);
int ada_library_invoke(ada_library *library, uint32_t index, const AdaStudioValue *inputs, uint32_t count, AdaStudioValue *output);
void ada_library_close(ada_library *library);
#endif

#ifndef _WIN32
int ada_child_read(int fd, uint8_t *bytes, uint32_t capacity, uint32_t *count);
typedef struct { int pid, input, output, error; } ada_child;
int ada_fs_descriptor(ada_file *file);
int ada_child_launch(int verified, const char *path, const char *directory,
                     const uint8_t *arguments, size_t count, int studio_helper, ada_child *child);
int ada_child_write(int fd, const uint8_t *bytes, uint32_t length);
void ada_child_wait(int pid);
void ada_child_stop(int pid);
int ada_child_reap(int pid);
#endif

#ifdef __cplusplus
}
#endif
#endif
