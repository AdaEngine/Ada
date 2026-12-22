#include "CWindowsWebSocket.h"

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winhttp.h>
#include <stdlib.h>

typedef struct Operation {
    HANDLE complete;
    SRWLOCK lock;
    bool pending;
    DWORD error;
    WINHTTP_WEB_SOCKET_STATUS received;
} Operation;

struct AdaWindowsWebSocket {
    HINTERNET session;
    HINTERNET connection;
    HINTERNET request;
    HINTERNET socket;
    SRWLOCK handleLock;
    HANDLE requestClosed;
    HANDLE socketClosed;
    Operation handshake;
    Operation read;
    Operation write;
    bool watchesRequest;
    bool watchesSocket;
};

static void begin(Operation *operation) {
    AcquireSRWLockExclusive(&operation->lock);
    ResetEvent(operation->complete);
    operation->pending = true;
    ReleaseSRWLockExclusive(&operation->lock);
}

static void finish(Operation *operation, DWORD error, const WINHTTP_WEB_SOCKET_STATUS *received) {
    AcquireSRWLockExclusive(&operation->lock);
    if (operation->pending) {
        operation->pending = false;
        operation->error = error;
        if (received) operation->received = *received;
        SetEvent(operation->complete);
    }
    ReleaseSRWLockExclusive(&operation->lock);
}

static void CALLBACK completed(
    HINTERNET handle, DWORD_PTR context, DWORD status, void *info, DWORD infoLength
) {
    AdaWindowsWebSocket *state = (AdaWindowsWebSocket *)context;
    if (!state) return;
    if (handle == state->request) {
        switch (status) {
            case WINHTTP_CALLBACK_STATUS_SENDREQUEST_COMPLETE:
            case WINHTTP_CALLBACK_STATUS_HEADERS_AVAILABLE:
                finish(&state->handshake, ERROR_SUCCESS, NULL);
                break;
            case WINHTTP_CALLBACK_STATUS_REQUEST_ERROR:
                if (infoLength >= sizeof(WINHTTP_ASYNC_RESULT)) {
                    finish(&state->handshake, ((WINHTTP_ASYNC_RESULT *)info)->dwError, NULL);
                }
                break;
            case WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING:
                SetEvent(state->requestClosed);
                break;
        }
        return;
    }
    switch (status) {
        case WINHTTP_CALLBACK_STATUS_READ_COMPLETE:
            if (infoLength >= sizeof(WINHTTP_WEB_SOCKET_STATUS)) {
                finish(&state->read, ERROR_SUCCESS, info);
            } else {
                finish(&state->read, ERROR_INVALID_DATA, NULL);
            }
            break;
        case WINHTTP_CALLBACK_STATUS_WRITE_COMPLETE:
            finish(&state->write, ERROR_SUCCESS, NULL);
            break;
        case WINHTTP_CALLBACK_STATUS_REQUEST_ERROR:
            if (infoLength >= sizeof(WINHTTP_WEB_SOCKET_ASYNC_RESULT)) {
                const WINHTTP_WEB_SOCKET_ASYNC_RESULT *failure = info;
                if (failure->Operation == WINHTTP_WEB_SOCKET_RECEIVE_OPERATION) {
                    finish(&state->read, failure->AsyncResult.dwError, NULL);
                } else if (failure->Operation == WINHTTP_WEB_SOCKET_SEND_OPERATION) {
                    finish(&state->write, failure->AsyncResult.dwError, NULL);
                }
            }
            break;
        case WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING:
            finish(&state->read, ERROR_OPERATION_ABORTED, NULL);
            finish(&state->write, ERROR_OPERATION_ABORTED, NULL);
            SetEvent(state->socketClosed);
            break;
    }
}

static HANDLE event(void) {
    return CreateEventW(NULL, FALSE, FALSE, NULL);
}

static DWORD wait_for(Operation *operation, DWORD timeout) {
    DWORD result = WaitForSingleObject(operation->complete, timeout);
    if (result == WAIT_OBJECT_0) return operation->error;
    if (result == WAIT_TIMEOUT) return ERROR_TIMEOUT;
    return GetLastError();
}

AdaWindowsWebSocket *ada_web_socket_open(
    const uint16_t *host, uint16_t port, const uint16_t *path, bool secure, uint32_t *error
) {
    AdaWindowsWebSocket *state = calloc(1, sizeof(*state));
    if (!state) {
        *error = ERROR_OUTOFMEMORY;
        return NULL;
    }
    InitializeSRWLock(&state->handleLock);
    InitializeSRWLock(&state->handshake.lock);
    InitializeSRWLock(&state->read.lock);
    InitializeSRWLock(&state->write.lock);
    state->handshake.complete = event();
    state->read.complete = event();
    state->write.complete = event();
    state->requestClosed = event();
    state->socketClosed = CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!(state->handshake.complete && state->read.complete && state->write.complete && state->requestClosed && state->socketClosed)) {
        *error = ERROR_OUTOFMEMORY;
        goto failed;
    }
    state->session = WinHttpOpen(L"AdaEngine Relay", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, NULL, NULL, WINHTTP_FLAG_ASYNC);
    if (!state->session || !WinHttpSetTimeouts(state->session, 5000, 5000, 10000, 10000)) goto native_failure;
    state->connection = WinHttpConnect(state->session, (const wchar_t *)host, port, 0);
    if (!state->connection) goto native_failure;
    state->request = WinHttpOpenRequest(state->connection, L"GET", (const wchar_t *)path, NULL, NULL, NULL, secure ? WINHTTP_FLAG_SECURE : 0);
    if (!state->request) goto native_failure;
    DWORD_PTR context = (DWORD_PTR)state;
    DWORD redirects = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    if (!WinHttpSetOption(state->request, WINHTTP_OPTION_CONTEXT_VALUE, &context, sizeof(context)) ||
        !WinHttpSetOption(state->request, WINHTTP_OPTION_REDIRECT_POLICY, &redirects, sizeof(redirects)) ||
        !WinHttpSetOption(state->request, WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET, NULL, 0)) goto native_failure;
    const DWORD notifications = WINHTTP_CALLBACK_FLAG_ALL_COMPLETIONS | WINHTTP_CALLBACK_FLAG_HANDLES;
    if (WinHttpSetStatusCallback(state->request, completed, notifications, 0) == WINHTTP_INVALID_STATUS_CALLBACK) goto native_failure;
    state->watchesRequest = true;
    begin(&state->handshake);
    if (!WinHttpSendRequest(state->request, NULL, 0, NULL, 0, 0, context)) goto native_failure;
    *error = wait_for(&state->handshake, 15000);
    if (*error != ERROR_SUCCESS) goto failed;
    begin(&state->handshake);
    if (!WinHttpReceiveResponse(state->request, NULL)) goto native_failure;
    *error = wait_for(&state->handshake, 15000);
    if (*error != ERROR_SUCCESS) goto failed;
    DWORD status = 0, statusLength = sizeof(status);
    if (!WinHttpQueryHeaders(state->request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &status, &statusLength, NULL)) {
        goto native_failure;
    }
    if (status != 101) {
        *error = ERROR_WINHTTP_INVALID_SERVER_RESPONSE;
        goto failed;
    }
    state->socket = WinHttpWebSocketCompleteUpgrade(state->request, context);
    if (!state->socket) goto native_failure;
    // The upgraded handle inherits the request's callback and notification flags.
    state->watchesSocket = true;
    return state;

native_failure:
    *error = GetLastError();
failed:
    ada_web_socket_destroy(state);
    return NULL;
}

uint32_t ada_web_socket_send(AdaWindowsWebSocket *state, const void *bytes, uint32_t count, bool text) {
    WINHTTP_WEB_SOCKET_BUFFER_TYPE type = text ? WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE : WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE;
    AcquireSRWLockExclusive(&state->handleLock);
    begin(&state->write);
    DWORD error = state->socket ? WinHttpWebSocketSend(state->socket, type, (void *)bytes, count) : ERROR_OPERATION_ABORTED;
    ReleaseSRWLockExclusive(&state->handleLock);
    if (error != ERROR_SUCCESS) return error;
    error = wait_for(&state->write, 15000);
    if (error == ERROR_TIMEOUT) {
        ada_web_socket_cancel(state);
        // WinHTTP may still reference the caller's payload until the handle closes.
        WaitForSingleObject(state->socketClosed, INFINITE);
    }
    return error;
}

uint32_t ada_web_socket_receive(
    AdaWindowsWebSocket *state, void *bytes, uint32_t capacity, uint32_t *count, AdaWebSocketBufferType *type
) {
    AcquireSRWLockExclusive(&state->handleLock);
    begin(&state->read);
    DWORD error = state->socket ? WinHttpWebSocketReceive(state->socket, bytes, capacity, NULL, NULL) : ERROR_OPERATION_ABORTED;
    ReleaseSRWLockExclusive(&state->handleLock);
    if (error == ERROR_SUCCESS) error = wait_for(&state->read, INFINITE);
    if (error != ERROR_SUCCESS) return error;
    *count = state->read.received.dwBytesTransferred;
    switch (state->read.received.eBufferType) {
        case WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE: *type = AdaWebSocketBinaryMessage; break;
        case WINHTTP_WEB_SOCKET_BINARY_FRAGMENT_BUFFER_TYPE: *type = AdaWebSocketBinaryFragment; break;
        case WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE: *type = AdaWebSocketTextMessage; break;
        case WINHTTP_WEB_SOCKET_UTF8_FRAGMENT_BUFFER_TYPE: *type = AdaWebSocketTextFragment; break;
        case WINHTTP_WEB_SOCKET_CLOSE_BUFFER_TYPE: *type = AdaWebSocketCloseMessage; break;
        default: return ERROR_INVALID_DATA;
    }
    return ERROR_SUCCESS;
}

void ada_web_socket_cancel(AdaWindowsWebSocket *state) {
    AcquireSRWLockExclusive(&state->handleLock);
    if (state->socket) {
        WinHttpCloseHandle(state->socket);
        state->socket = NULL;
    }
    ReleaseSRWLockExclusive(&state->handleLock);
}

void ada_web_socket_destroy(AdaWindowsWebSocket *state) {
    ada_web_socket_cancel(state);
    if (state->watchesSocket) WaitForSingleObject(state->socketClosed, INFINITE);
    if (state->request) WinHttpCloseHandle(state->request);
    if (state->watchesRequest) WaitForSingleObject(state->requestClosed, INFINITE);
    if (state->connection) WinHttpCloseHandle(state->connection);
    if (state->session) WinHttpCloseHandle(state->session);
    if (state->handshake.complete) CloseHandle(state->handshake.complete);
    if (state->read.complete) CloseHandle(state->read.complete);
    if (state->write.complete) CloseHandle(state->write.complete);
    if (state->requestClosed) CloseHandle(state->requestClosed);
    if (state->socketClosed) CloseHandle(state->socketClosed);
    free(state);
}
#endif
