#ifndef ADA_WINDOWS_WEB_SOCKET_H
#define ADA_WINDOWS_WEB_SOCKET_H

#include <stdbool.h>
#include <stdint.h>

typedef struct AdaWindowsWebSocket AdaWindowsWebSocket;

typedef enum AdaWebSocketBufferType {
    AdaWebSocketBinaryMessage,
    AdaWebSocketBinaryFragment,
    AdaWebSocketTextMessage,
    AdaWebSocketTextFragment,
    AdaWebSocketCloseMessage
} AdaWebSocketBufferType;

AdaWindowsWebSocket *ada_web_socket_open(
    const uint16_t *host, uint16_t port, const uint16_t *path, bool secure, uint32_t *error
);
uint32_t ada_web_socket_send(AdaWindowsWebSocket *socket, const void *bytes, uint32_t count, bool text);
uint32_t ada_web_socket_receive(
    AdaWindowsWebSocket *socket, void *bytes, uint32_t capacity, uint32_t *count, AdaWebSocketBufferType *type
);
void ada_web_socket_cancel(AdaWindowsWebSocket *socket);
void ada_web_socket_destroy(AdaWindowsWebSocket *socket);

#endif
