#if defined(__ANDROID__) || defined(__linux__)
#include "CWindowsPlayer.h"
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <stdio.h>
#include <sys/socket.h>
#include <unistd.h>

uintptr_t ada_player_borrow(uintptr_t value) {
    return (uintptr_t)fcntl((int)value, F_DUPFD_CLOEXEC, 0);
}

void ada_player_release(uintptr_t value) {
    if (value != UINTPTR_MAX) close((int)value);
}

void ada_player_close(uintptr_t value) {
    if (value == UINTPTR_MAX) return;
    shutdown((int)value, SHUT_RDWR);
    ada_player_release(value);
}

uintptr_t ada_player_listen(uint16_t *port) {
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return UINTPTR_MAX;
    struct sockaddr_in address = {.sin_family = AF_INET, .sin_port = htons(*port)};
    socklen_t size = sizeof(address);
    if (bind(fd, (struct sockaddr *)&address, size) || listen(fd, 4) ||
        getsockname(fd, (struct sockaddr *)&address, &size)) {
        close(fd);
        return UINTPTR_MAX;
    }
    *port = ntohs(address.sin_port);
    return (uintptr_t)fd;
}

uintptr_t ada_player_accept(uintptr_t listener) {
    int fd;
    do { fd = accept((int)listener, NULL, NULL); } while (fd < 0 && errno == EINTR);
    if (fd >= 0) fcntl(fd, F_SETFD, FD_CLOEXEC);
    return (uintptr_t)fd;
}

uintptr_t ada_player_connect(const char *host, uint16_t port) {
    struct addrinfo hints = {.ai_socktype = SOCK_STREAM}, *addresses = NULL;
    char service[6];
    snprintf(service, sizeof(service), "%u", (unsigned)port);
    if (getaddrinfo(host, service, &hints, &addresses)) return UINTPTR_MAX;
    int fd = -1;
    for (struct addrinfo *a = addresses; a; a = a->ai_next) {
        fd = socket(a->ai_family, SOCK_STREAM | SOCK_CLOEXEC, a->ai_protocol);
        if (fd < 0) continue;
        if (!connect(fd, a->ai_addr, a->ai_addrlen)) break;
        close(fd);
        fd = -1;
    }
    freeaddrinfo(addresses);
    return (uintptr_t)fd;
}

int ada_player_read(uintptr_t fd, void *data, size_t size) {
    char *bytes = data;
    while (size) {
        ssize_t count = recv((int)fd, bytes, size, 0);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return 0;
        bytes += count;
        size -= (size_t)count;
    }
    return 1;
}

int ada_player_write(uintptr_t fd, const void *data, size_t size) {
    const char *bytes = data;
    while (size) {
        ssize_t count = send((int)fd, bytes, size, MSG_NOSIGNAL);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return 0;
        bytes += count;
        size -= (size_t)count;
    }
    return 1;
}
#endif
