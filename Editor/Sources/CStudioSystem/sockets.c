// Scoped, non-blocking clients and loopback listeners. One serial I/O owner
// drives a connection. Cancellation only sets a flag, never closes a reused fd.
#include "CStudioSystem.h"
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define SECURITY_WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <winternl.h>
#include <security.h>
#define SCHANNEL_USE_BLACKLISTS
#include <schannel.h>
#include <process.h>
typedef SOCKET fd_t;
typedef int addr_size;
#define BAD_FD INVALID_SOCKET
#define close_fd closesocket
#define SEND_FLAGS 0
static int pending(void) {
    int err = WSAGetLastError();
    return err == WSAEWOULDBLOCK || err == WSAEINPROGRESS || err == WSAEINTR;
}
static uint64_t now_ms(void) { return GetTickCount64(); }
static void pause_dns(void) { Sleep(10); }
static INIT_ONCE started = INIT_ONCE_STATIC_INIT;
static BOOL CALLBACK initialize(PINIT_ONCE once, PVOID parameter, PVOID *result) {
    (void)once; (void)parameter; (void)result;
    WSADATA data;
    return WSAStartup(MAKEWORD(2, 2), &data) == 0;
}
#else
#include <arpa/inet.h>
#include <curl/curl.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <poll.h>
#include <pthread.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
typedef int fd_t;
typedef socklen_t addr_size;
#define BAD_FD (-1)
#define close_fd close
#ifdef __APPLE__
#define SEND_FLAGS 0
#else
#define SEND_FLAGS MSG_NOSIGNAL
#endif
static int pending(void) { return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINPROGRESS || errno == EINTR; }
static uint64_t now_ms(void) {
    struct timespec value;
    clock_gettime(CLOCK_MONOTONIC, &value);
    return (uint64_t)value.tv_sec * 1000 + value.tv_nsec / 1000000;
}
static void pause_dns(void) { struct timespec delay = {0, 10000000}; nanosleep(&delay, NULL); }
static pthread_once_t started = PTHREAD_ONCE_INIT;
static int initialized = 0;
static void initialize(void) { initialized = curl_global_init(CURL_GLOBAL_DEFAULT) == CURLE_OK; }
#endif

typedef struct sockaddr_storage address;
typedef struct sockaddr sa;
typedef struct sockaddr_in ip4;
typedef struct sockaddr_in6 ip6;

struct ada_net {
    fd_t fd;
    atomic_int cancelled;
    int mode, accepted;
#ifdef _WIN32
    CredHandle credentials;
    CtxtHandle context;
    SecPkgContext_StreamSizes sizes;
    unsigned char incoming[65536];
    unsigned long used;
#else
    CURL *tls;
#endif
};

ada_net *ada_net_create(void) {
#ifdef _WIN32
    if (!InitOnceExecuteOnce(&started, initialize, NULL, NULL)) return NULL;
#else
    pthread_once(&started, initialize);
    if (!initialized) return NULL;
#endif
    ada_net *net = calloc(1, sizeof(*net));
    if (net) {
        net->fd = BAD_FD;
        atomic_init(&net->cancelled, 0);
#ifdef _WIN32
        SecInvalidateHandle(&net->credentials);
        SecInvalidateHandle(&net->context);
#endif
    }
    return net;
}

void ada_net_cancel(ada_net *net) { if (net) atomic_store(&net->cancelled, 1); }

void ada_net_destroy(ada_net *net) {
    if (!net) return;
#ifdef _WIN32
    if (SecIsValidHandle(&net->context)) DeleteSecurityContext(&net->context);
    if (SecIsValidHandle(&net->credentials)) FreeCredentialsHandle(&net->credentials);
#else
    if (net->tls) {
        curl_easy_cleanup(net->tls);
        net->fd = BAD_FD;
    }
#endif
    if (net->fd != BAD_FD) close_fd(net->fd);
    free(net);
}

static int configure(fd_t fd) {
#ifdef _WIN32
    u_long flag = 1;
    return !ioctlsocket(fd, FIONBIO, &flag) && SetHandleInformation((HANDLE)fd, HANDLE_FLAG_INHERIT, 0);
#else
#ifdef __APPLE__
    int flag = 1;
    if (setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &flag, sizeof(flag))) return 0;
#endif
    return !fcntl(fd, F_SETFD, FD_CLOEXEC) && !fcntl(fd, F_SETFL, O_NONBLOCK);
#endif
}

static int wait_io(ada_net *net, int writing, uint64_t end) {
    do {
        if (atomic_load(&net->cancelled)) return ADA_OS_CANCELLED;
#ifdef _WIN32
        WSAPOLLFD item = { net->fd, writing ? POLLWRNORM : POLLRDNORM, 0 };
        int n = WSAPoll(&item, 1, 25);
#else
        struct pollfd item = { net->fd, writing ? POLLOUT : POLLIN, 0 };
        int n = poll(&item, 1, 25);
#endif
        if (n > 0) return ADA_OS_OK;
        if (n < 0 && !pending()) return ADA_OS_IO;
        if (!end) return ADA_NET_AGAIN;
    } while (now_ms() < end);
    return ADA_OS_TIMEOUT;
}

static int loopback(const address *dest) {
    if (dest->ss_family == AF_INET) return ntohl(((const ip4 *)dest)->sin_addr.s_addr) == 0x7f000001u;
    return dest->ss_family == AF_INET6 && IN6_IS_ADDR_LOOPBACK(&((const ip6 *)dest)->sin6_addr);
}

// DNS names cannot silently stand in for literal LAN or loopback grants.
// Use the chosen address for the entire connection, including TLS.
static int permitted(const address *dest, int literal) {
    if (dest->ss_family == AF_INET) {
        uint32_t ip = ntohl(((const ip4 *)dest)->sin_addr.s_addr);
        unsigned a = ip >> 24, b = (ip >> 16) & 255;
        if (a == 0 || a >= 224 || (ip & 255) == 255) return 0;
        if (literal) return a != 127 || loopback(dest);
        return a != 10 && a != 127 && !(a == 100 && b >= 64 && b < 128) &&
               !(a == 169 && b == 254) && !(a == 172 && b >= 16 && b < 32) &&
               !(a == 192 && (b == 0 || b == 168)) && !(a == 198 && (b == 18 || b == 19));
    }
    if (dest->ss_family != AF_INET6) return 0;
    if (literal) return loopback(dest);
    const uint8_t *ip = (const uint8_t *)&((const ip6 *)dest)->sin6_addr;
    return (ip[0] & 0xe0) == 0x20 && !(ip[0] == 0x20 && ip[1] == 2);
}

typedef struct {
    char host[254];
    int type;
    address selected;
    atomic_int finished, references;
} lookup;
static atomic_int resolvers;

static void release_lookup(lookup *work) {
    if (atomic_fetch_sub(&work->references, 1) == 1) {
        atomic_fetch_sub(&resolvers, 1);
        free(work);
    }
}

#ifdef _WIN32
static unsigned __stdcall resolve_name(void *context) {
#else
static void *resolve_name(void *context) {
#endif
    lookup *work = context;
    struct addrinfo hints = {0}, *results;
    hints.ai_socktype = work->type;
    if (!getaddrinfo(work->host, NULL, &hints, &results)) {
        for (struct addrinfo *it = results; it; it = it->ai_next) {
            address candidate = {0};
            if (it->ai_addrlen > sizeof(candidate)) continue;
            memcpy(&candidate, it->ai_addr, it->ai_addrlen);
            if (!permitted(&candidate, 0)) continue;
            work->selected = candidate;
            if (candidate.ss_family == AF_INET) break;
        }
        freeaddrinfo(results);
    }
    atomic_store(&work->finished, 1);
    release_lookup(work);
    return 0;
}

static int resolve(ada_net *net, const char *host, int type, address *dest, uint64_t end) {
    if (!strcmp(host, "[::1]")) {
        dest->ss_family = AF_INET6;
        return inet_pton(AF_INET6, "::1", &((ip6 *)dest)->sin6_addr) == 1 ? ADA_OS_OK : ADA_OS_IO;
    }
    if (inet_pton(AF_INET, host, &((ip4 *)dest)->sin_addr) == 1) {
        dest->ss_family = AF_INET;
        return permitted(dest, 1) ? ADA_OS_OK : ADA_OS_DENIED;
    }
    if (net->mode == ADA_NET_LISTEN || net->mode == ADA_NET_BIND) return ADA_OS_DENIED;
    // Bound stalled system resolvers independently of task cancellation.
    if (atomic_fetch_add(&resolvers, 1) >= 8) { atomic_fetch_sub(&resolvers, 1); return ADA_OS_LIMIT; }
    lookup *work = calloc(1, sizeof(*work));
    if (!work) { atomic_fetch_sub(&resolvers, 1); return ADA_OS_LIMIT; }
    atomic_init(&work->references, 2);
    atomic_init(&work->finished, 0);
    memcpy(work->host, host, strlen(host) + 1);
    work->type = type;
#ifdef _WIN32
    uintptr_t thread = _beginthreadex(NULL, 0, resolve_name, work, 0, NULL);
    int error = !thread;
    if (thread) CloseHandle((HANDLE)thread);
#else
    pthread_t thread;
    int error = pthread_create(&thread, NULL, resolve_name, work);
    if (!error) pthread_detach(thread);
#endif
    if (error) {
        release_lookup(work);
        release_lookup(work);
        return ADA_OS_IO;
    }
    int result = ADA_OS_DENIED;
    while (!atomic_load(&work->finished)) {
        if (atomic_load(&net->cancelled)) { result = ADA_OS_CANCELLED; break; }
        if (now_ms() >= end) { result = ADA_OS_TIMEOUT; break; }
        pause_dns();
    }
    if (result == ADA_OS_DENIED && work->selected.ss_family) {
        *dest = work->selected;
        result = ADA_OS_OK;
    }
    release_lookup(work);
    return result;
}

static int raw_send(ada_net *net, const uint8_t *bytes, uint32_t count, uint64_t end) {
    const int udp = net->mode == ADA_NET_UDP || net->mode == ADA_NET_BIND;
    do {
        if (atomic_load(&net->cancelled)) return ADA_OS_CANCELLED;
        if (now_ms() >= end) return ADA_OS_TIMEOUT;
        int n = (int)send(net->fd, (const char *)bytes, (int)count, SEND_FLAGS);
        if (n < 0 && pending()) {
            int error = wait_io(net, 1, end);
            if (error) return error;
            continue;
        }
        if (n < 0 || (udp && (uint32_t)n != count) || (!n && count)) return ADA_OS_IO;
        if ((uint32_t)n == count) return ADA_OS_OK;
        bytes += n;
        count -= (uint32_t)n;
    } while (count);
    return ADA_OS_OK;
}

#ifdef _WIN32
#include "ada_schannel.h"
#else
static int interrupted(void *context, curl_off_t t, curl_off_t n, curl_off_t u, curl_off_t v) {
    (void)t; (void)n; (void)u; (void)v;
    return atomic_load(&((ada_net *)context)->cancelled);
}

// Connect directly to the vetted IP. Preserve the declared hostname for SNI
// and trust verification. No proxy, redirects, cookies or HTTP transaction.
static int tls_open(ada_net *net, const char *host, uint16_t port, const address *dest) {
    char numeric[INET6_ADDRSTRLEN], route[640], url[300];
    int v6 = dest->ss_family == AF_INET6;
    const void *ip = v6 ? (const void *)&((const ip6 *)dest)->sin6_addr : (const void *)&((const ip4 *)dest)->sin_addr;
    if (!inet_ntop(dest->ss_family, ip, numeric, sizeof(numeric))) return ADA_OS_DENIED;
    snprintf(url, sizeof(url), "https://%s:%u/", host, (unsigned)port);
    snprintf(route, sizeof(route), "::%s%s%s:%u", v6 ? "[" : "", numeric, v6 ? "]" : "", (unsigned)port);
    net->tls = curl_easy_init();
    if (!net->tls) return ADA_OS_IO;
    struct curl_slist *routes = curl_slist_append(NULL, route);
    if (!routes) return ADA_OS_LIMIT;
    CURL *tls = net->tls;
    int result = ADA_OS_IO;
#define SET(opt, val) if (curl_easy_setopt(tls, opt, val) != CURLE_OK) goto cleanup
    SET(CURLOPT_URL, url);
    SET(CURLOPT_CONNECT_TO, routes);
    SET(CURLOPT_PROXY, "");
    SET(CURLOPT_CONNECT_ONLY, 1L);
    SET(CURLOPT_NOSIGNAL, 1L);
    SET(CURLOPT_HTTP_VERSION, (long)CURL_HTTP_VERSION_1_1);
    SET(CURLOPT_SSL_ENABLE_ALPN, 0L);
    SET(CURLOPT_SSL_VERIFYHOST, 2L);
    SET(CURLOPT_SSL_VERIFYPEER, 1L);
    SET(CURLOPT_SSLVERSION, (long)CURL_SSLVERSION_TLSv1_2);
    SET(CURLOPT_TIMEOUT_MS, 10000L);
    SET(CURLOPT_NOPROGRESS, 0L);
    SET(CURLOPT_XFERINFOFUNCTION, interrupted);
    SET(CURLOPT_XFERINFODATA, net);
#undef SET
    CURLcode outcome = curl_easy_perform(tls);
    if (outcome == CURLE_OK && curl_easy_getinfo(tls, CURLINFO_ACTIVESOCKET, &net->fd) == CURLE_OK && net->fd != BAD_FD)
        result = ADA_OS_OK;
    else if (outcome == CURLE_OPERATION_TIMEDOUT) result = ADA_OS_TIMEOUT;
cleanup:
    curl_easy_setopt(tls, CURLOPT_CONNECT_TO, NULL);
    curl_slist_free_all(routes);
    return result;
}

static int tls_send(ada_net *net, const uint8_t *data, uint32_t size, uint64_t end) {
    while (size) {
        if (atomic_load(&net->cancelled)) return ADA_OS_CANCELLED;
        if (now_ms() >= end) return ADA_OS_TIMEOUT;
        size_t used = 0;
        CURLcode code = curl_easy_send(net->tls, data, size, &used);
        if (code == CURLE_AGAIN) {
            int result = wait_io(net, 1, end);
            if (result) return result;
            continue;
        }
        if (code != CURLE_OK || !used) return ADA_OS_IO;
        data += used;
        size -= (uint32_t)used;
    }
    return ADA_OS_OK;
}

static int tls_read(ada_net *net, uint8_t *bytes, uint32_t capacity, uint32_t *count) {
    size_t size = 0;
    CURLcode code = curl_easy_recv(net->tls, bytes, capacity, &size);
    if (code == CURLE_AGAIN) {
        int result = wait_io(net, 0, 0);
        return result ? result : ADA_NET_AGAIN;
    }
    if (code != CURLE_OK) return ADA_OS_IO;
    *count = (uint32_t)size;
    return size ? ADA_OS_OK : ADA_OS_CLOSED;
}
#endif

int ada_net_open(ada_net *net, const char *host, uint16_t port, int mode) {
    if (!net || net->fd != BAD_FD || !host || !*host || strlen(host) > 253 || !port ||
        mode < ADA_NET_STREAM || mode > ADA_NET_BIND) return ADA_OS_DENIED;
    net->mode = mode;
    const uint64_t end = now_ms() + 10000;
    const int type = mode == ADA_NET_UDP || mode == ADA_NET_BIND ? SOCK_DGRAM : SOCK_STREAM;
    address dest = {0};
    int result = resolve(net, host, type, &dest, end);
    if (result) return result;
    if (atomic_load(&net->cancelled)) return ADA_OS_CANCELLED;
    int v6 = dest.ss_family == AF_INET6;
    if (v6) ((ip6 *)&dest)->sin6_port = htons(port);
    else ((ip4 *)&dest)->sin_port = htons(port);
    addr_size length = v6 ? sizeof(ip6) : sizeof(ip4);
#ifndef _WIN32
    if (mode == ADA_NET_TLS) return tls_open(net, host, port, &dest);
#endif
    net->fd = socket(dest.ss_family, type, 0);
    if (net->fd == BAD_FD || !configure(net->fd)) return ADA_OS_IO;
    if (mode == ADA_NET_LISTEN || mode == ADA_NET_BIND) {
        if (!loopback(&dest)) return ADA_OS_DENIED;
#ifdef _WIN32
        int one = 1;
        if (setsockopt(net->fd, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, (char *)&one, sizeof(one))) return ADA_OS_IO;
#endif
        if (bind(net->fd, (const sa *)&dest, length)) return ADA_OS_IO;
        if (mode == ADA_NET_LISTEN && listen(net->fd, 1)) return ADA_OS_IO;
        return ADA_OS_OK;
    }
    if (connect(net->fd, (const sa *)&dest, length)) {
        if (!pending()) return ADA_OS_IO;
        int error = 0;
        addr_size size = sizeof(error);
        result = wait_io(net, 1, end);
        if (result) return result;
        if (getsockopt(net->fd, SOL_SOCKET, SO_ERROR, (char *)&error, &size) || error) return ADA_OS_IO;
    }
#ifdef _WIN32
    if (mode == ADA_NET_TLS) return tls_open(net, host, end);
#endif
    return ADA_OS_OK;
}

int ada_net_send(ada_net *net, const uint8_t *bytes, uint32_t count) {
    if (!net || net->fd == BAD_FD || (!bytes && count)) return ADA_OS_CLOSED;
    if ((net->mode == ADA_NET_LISTEN || net->mode == ADA_NET_BIND) && !net->accepted) return ADA_OS_DENIED;
    if (count > 1048590 || ((net->mode == ADA_NET_UDP || net->mode == ADA_NET_BIND) && count > 65507))
        return ADA_OS_LIMIT;
    const uint64_t end = now_ms() + 10000;
    if (net->mode == ADA_NET_TLS) return tls_send(net, bytes, count, end);
    return raw_send(net, bytes ? bytes : (const uint8_t *)"", count, end);
}

int ada_net_receive(ada_net *net, uint8_t *bytes, uint32_t capacity, uint32_t *count) {
    if (!net || net->fd == BAD_FD || !bytes || !count || capacity < 65536 || capacity > 1048576) return ADA_OS_CLOSED;
    *count = 0;
    if (atomic_load(&net->cancelled)) return ADA_OS_CANCELLED;
    if (net->mode == ADA_NET_TLS) return tls_read(net, bytes, capacity, count);
    int status = wait_io(net, 0, 0);
    if (status) return status;
    address client = {0};
    addr_size size = sizeof(client);
    if (net->mode == ADA_NET_LISTEN && !net->accepted) {
        fd_t fd = accept(net->fd, (sa *)&client, &size);
        if (fd == BAD_FD) return pending() ? ADA_NET_AGAIN : ADA_OS_IO;
        if (!loopback(&client) || !configure(fd)) { close_fd(fd); return ADA_OS_DENIED; }
        close_fd(net->fd);
        net->fd = fd;
        net->accepted = 1;
        return ADA_NET_ACCEPTED;
    }
    int n;
    if (net->mode == ADA_NET_BIND && !net->accepted) {
        n = (int)recvfrom(net->fd, (char *)bytes, (int)capacity, 0, (sa *)&client, &size);
        if (n >= 0) {
            if (!loopback(&client) || connect(net->fd, (sa *)&client, size)) return ADA_OS_DENIED;
            net->accepted = 1;
        }
    } else {
        n = (int)recv(net->fd, (char *)bytes, (int)capacity, 0);
    }
    if (n < 0) return pending() ? ADA_NET_AGAIN : ADA_OS_IO;
    if (!n && net->mode != ADA_NET_UDP && net->mode != ADA_NET_BIND) return ADA_OS_CLOSED;
    *count = (uint32_t)n;
    return ADA_OS_OK;
}
