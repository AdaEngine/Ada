// Private Schannel implementation. All credentials, ciphertext, and SSPI
// handles are confined to one ada_net I/O queue. Never send client credentials.
static int tls_fill(ada_net *net, uint64_t end) {
    if (net->used >= sizeof(net->incoming)) return ADA_OS_LIMIT;
    int status = wait_io(net, 0, end);
    if (status) return status;
    int n = recv(net->fd, (char *)net->incoming + net->used, (int)sizeof(net->incoming) - net->used, 0);
    if (n < 0 && pending()) return ADA_NET_AGAIN;
    if (n <= 0) return ADA_OS_IO;
    net->used += (unsigned long)n;
    return ADA_OS_OK;
}

static int tls_consume(ada_net *net, SecBuffer *buffers, int length) {
    unsigned long extra = 0;
    for (int i = 0; i < length; ++i) {
        if (buffers[i].BufferType == SECBUFFER_EXTRA) extra = buffers[i].cbBuffer;
    }
    if (extra && extra >= net->used) return ADA_OS_PROTOCOL;
    if (extra) memmove(net->incoming, net->incoming + net->used - extra, extra);
    net->used = extra;
    return ADA_OS_OK;
}

static int tls_open(ada_net *net, const char *host, uint64_t end) {
    TimeStamp validity;
    SCH_CREDENTIALS policy = {0};
    TLS_PARAMETERS protocols = {0};
    protocols.grbitDisabledProtocols = SP_PROT_SSL2_CLIENT | SP_PROT_SSL3_CLIENT |
                                      SP_PROT_TLS1_0_CLIENT | SP_PROT_TLS1_1_CLIENT;
    policy.dwVersion = SCH_CREDENTIALS_VERSION;
    policy.dwFlags = SCH_CRED_AUTO_CRED_VALIDATION | SCH_CRED_NO_DEFAULT_CREDS | SCH_USE_STRONG_CRYPTO;
    policy.cTlsParameters = 1;
    policy.pTlsParameters = &protocols;
    SECURITY_STATUS status = AcquireCredentialsHandleA(NULL, UNISP_NAME_A, SECPKG_CRED_OUTBOUND, NULL,
        &policy, NULL, NULL, &net->credentials, &validity);
    if (status != SEC_E_OK) return ADA_OS_IO;
    const unsigned long flags = ISC_REQ_ALLOCATE_MEMORY | ISC_REQ_CONFIDENTIALITY | ISC_REQ_STREAM |
        ISC_REQ_REPLAY_DETECT | ISC_REQ_SEQUENCE_DETECT | ISC_REQ_USE_SUPPLIED_CREDS;
    unsigned long granted = 0;
    for (int step = 0; step < 256; ++step) {
        if (atomic_load(&net->cancelled)) return ADA_OS_CANCELLED;
        if (now_ms() >= end) return ADA_OS_TIMEOUT;
        SecBuffer token = {0, SECBUFFER_TOKEN, NULL};
        SecBufferDesc output = {SECBUFFER_VERSION, 1, &token};
        SecBuffer buffers[2] = {{net->used, SECBUFFER_TOKEN, net->incoming}, {0, SECBUFFER_EMPTY, NULL}};
        SecBufferDesc input = {SECBUFFER_VERSION, 2, buffers};
        status = InitializeSecurityContextA(&net->credentials, step ? &net->context : NULL,
            (char *)(!strcmp(host, "[::1]") ? "::1" : host), flags, 0, SECURITY_NATIVE_DREP,
            step ? &input : NULL, 0, &net->context, &output, &granted, &validity);
        if (token.pvBuffer) {
            int error = ADA_OS_OK;
            if (token.cbBuffer && (status == SEC_E_OK || status == SEC_I_CONTINUE_NEEDED))
                error = raw_send(net, token.pvBuffer, token.cbBuffer, end);
            FreeContextBuffer(token.pvBuffer);
            if (error) return error;
        }
        if (status != SEC_E_OK && status != SEC_I_CONTINUE_NEEDED && status != SEC_E_INCOMPLETE_MESSAGE)
            return ADA_OS_IO;
        if (status != SEC_E_INCOMPLETE_MESSAGE && tls_consume(net, buffers, 2)) return ADA_OS_PROTOCOL;
        if (status == SEC_E_OK) {
            if (!(granted & ISC_RET_CONFIDENTIALITY) ||
                QueryContextAttributes(&net->context, SECPKG_ATTR_STREAM_SIZES, &net->sizes) != SEC_E_OK ||
                !net->sizes.cbMaximumMessage || (uint64_t)net->sizes.cbMaximumMessage +
                net->sizes.cbHeader + net->sizes.cbTrailer > 65536) return ADA_OS_PROTOCOL;
            return ADA_OS_OK;
        }
        if (status == SEC_E_INCOMPLETE_MESSAGE || !net->used) {
            int result = tls_fill(net, end);
            if (result && result != ADA_NET_AGAIN) return result;
        }
    }
    return ADA_OS_LIMIT;
}

static int tls_send(ada_net *net, const uint8_t *bytes, uint32_t count, uint64_t end) {
    uint8_t record[65536];
    while (count) {
        unsigned long n = count < net->sizes.cbMaximumMessage ? count : net->sizes.cbMaximumMessage;
        unsigned long prefix = net->sizes.cbHeader;
        memcpy(record + prefix, bytes, n);
        SecBuffer buffers[4] = {
            {prefix, SECBUFFER_STREAM_HEADER, record},
            {n, SECBUFFER_DATA, record + prefix},
            {net->sizes.cbTrailer, SECBUFFER_STREAM_TRAILER, record + prefix + n},
            {0, SECBUFFER_EMPTY, NULL}
        };
        SecBufferDesc data = { SECBUFFER_VERSION, 4, buffers };
        if (EncryptMessage(&net->context, 0, &data, 0) != SEC_E_OK) return ADA_OS_IO;
        int result = raw_send(net, record, buffers[0].cbBuffer + buffers[1].cbBuffer + buffers[2].cbBuffer, end);
        if (result) return result;
        count -= n;
        bytes += n;
    }
    return ADA_OS_OK;
}

static int tls_read(ada_net *net, uint8_t *bytes, uint32_t capacity, uint32_t *count) {
    if (!net->used) {
        int result = tls_fill(net, 0);
        if (result) return result;
    }
    SecBuffer buffers[4] = {{net->used, SECBUFFER_DATA, net->incoming}, {0}, {0}, {0}};
    SecBufferDesc message = {SECBUFFER_VERSION, 4, buffers};
    SECURITY_STATUS status = DecryptMessage(&net->context, &message, 0, NULL);
    if (status == SEC_I_CONTEXT_EXPIRED) return ADA_OS_CLOSED;
    if (status == SEC_E_INCOMPLETE_MESSAGE) {
        int result = tls_fill(net, 0);
        return result ? result : ADA_NET_AGAIN;
    }
    if (status != SEC_E_OK) return ADA_OS_IO;
    for (int i = 0; i < 4; ++i) {
        if (buffers[i].BufferType != SECBUFFER_DATA || !buffers[i].cbBuffer) continue;
        if (buffers[i].cbBuffer > capacity) return ADA_OS_LIMIT;
        memcpy(bytes, buffers[i].pvBuffer, buffers[i].cbBuffer);
        *count = buffers[i].cbBuffer;
    }
    if (tls_consume(net, buffers, 4)) return ADA_OS_PROTOCOL;
    return *count ? ADA_OS_OK : ADA_NET_AGAIN;
}
