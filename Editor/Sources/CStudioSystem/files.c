// Relative I/O for Studio tools. Keep an open parent while staging or mutating a leaf.
// All paths are UTF-8. Only the trusted host supplies the absolute root.
#ifdef _WIN32
#define _CRT_SECURE_NO_WARNINGS
#else
#define _GNU_SOURCE
#endif
#include "CStudioSystem.h"
#include <stdlib.h>
#include <string.h>

enum { NAME_BYTES = 256, PATH_BYTES = 2049 };
static int component(const char *s) {
    size_t n = strlen(s);
    return n && n < NAME_BYTES && s[n-1] != '.' && s[n-1] != ' ' && !strpbrk(s, "/\\:");
}

#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winternl.h>

// The user SDK declares NtCreateFile but only the driver headers declare its
// companion for root-relative, handle-based rename (FileRenameInformation).
NTSYSAPI NTSTATUS NTAPI NtSetInformationFile(HANDLE, PIO_STATUS_BLOCK, PVOID, ULONG, FILE_INFORMATION_CLASS);

typedef HANDLE handle;
#define INVALID INVALID_HANDLE_VALUE
#define dispose CloseHandle

static int failure(void) {
    switch (GetLastError()) {
    case ERROR_PATH_NOT_FOUND: case ERROR_FILE_NOT_FOUND: return ADA_OS_MISSING;
    case ERROR_ALREADY_EXISTS: case ERROR_FILE_EXISTS: return ADA_OS_EXISTS;
    case ERROR_ACCESS_DENIED: case ERROR_SHARING_VIOLATION: case ERROR_INVALID_NAME:
    case ERROR_DIRECTORY: case ERROR_CANT_ACCESS_FILE: return ADA_OS_DENIED;
    default: return ADA_OS_IO;
    }
}

static int describe(handle h, ada_file_info *info) {
    BY_HANDLE_FILE_INFORMATION item;
    if (!GetFileInformationByHandle(h, &item)) return failure();
    if (GetFileType(h) != FILE_TYPE_DISK || (item.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) return ADA_OS_DENIED;
    info->directory = (item.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
    if (!info->directory && item.nNumberOfLinks != 1) return ADA_OS_DENIED;
    info->size = ((uint64_t)item.nFileSizeHigh << 32) | item.nFileSizeLow;
    uint64_t ticks = ((uint64_t)item.ftLastWriteTime.dwHighDateTime << 32) | item.ftLastWriteTime.dwLowDateTime;
    info->modified = (int64_t)(ticks / 10000000) - 11644473600LL;
    return ADA_OS_OK;
}

static handle root_handle(const char *root) {
    WCHAR path[32768], resolved[32768];
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, root, -1, path, 32768);
    if (count < 4 || path[1] != ':') return INVALID;
    for (int i = 0; i < count; ++i) if (path[i] == '/') path[i] = '\\';
    while (count > 4 && path[count-2] == '\\') path[--count-1] = 0;
    if (path[2] != '\\') return INVALID;
    handle h = CreateFileW(path, FILE_READ_ATTRIBUTES | FILE_TRAVERSE | FILE_LIST_DIRECTORY | SYNCHRONIZE,
                           FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING,
                           FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (h == INVALID) return INVALID;
    DWORD size = GetFinalPathNameByHandleW(h, resolved, 32768, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
    ada_file_info info;
    if (size <= 4 || size >= 32768 || _wcsnicmp(resolved, L"\\\\?\\", 4) ||
        _wcsicmp(resolved+4, path) || describe(h, &info) || !info.directory) {
        dispose(h);
        return INVALID;
    }
    return h;
}

static int open_child(handle parent, const char *name, int directory, int create, int modify, handle *out) {
    WCHAR wide[NAME_BYTES];
    if (!component(name) || !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, name, -1, wide, NAME_BYTES))
        return ADA_OS_DENIED;
    UNICODE_STRING leaf;
    RtlInitUnicodeString(&leaf, wide);
    OBJECT_ATTRIBUTES attr;
    InitializeObjectAttributes(&attr, &leaf, OBJ_CASE_INSENSITIVE, parent, NULL);
    IO_STATUS_BLOCK status;
    ACCESS_MASK access = SYNCHRONIZE | FILE_READ_ATTRIBUTES;
    if (directory == 1) access |= FILE_LIST_DIRECTORY | FILE_TRAVERSE;
    if (!directory) access |= create ? FILE_WRITE_DATA : FILE_READ_DATA;
    if (modify) access |= DELETE;
    ULONG options = FILE_SYNCHRONOUS_IO_NONALERT | FILE_OPEN_REPARSE_POINT;
    if (directory >= 0) options |= directory ? FILE_DIRECTORY_FILE : FILE_NON_DIRECTORY_FILE;
    handle h;
    NTSTATUS result = NtCreateFile(&h, access, &attr, &status, NULL, FILE_ATTRIBUTE_NORMAL,
                                   FILE_SHARE_READ | (directory ? FILE_SHARE_WRITE : 0),
                                   create ? FILE_CREATE : FILE_OPEN, options, NULL, 0);
    if (result < 0) {
        SetLastError(RtlNtStatusToDosError(result));
        return failure();
    }
    ada_file_info info;
    int err = describe(h, &info);
    if (err) { dispose(h); return err; }
    *out = h;
    return ADA_OS_OK;
}

static int discard(handle parent, const char *name, handle h) {
    (void)parent; (void)name;
    FILE_DISPOSITION_INFO info = { TRUE };
    return SetFileInformationByHandle(h, FileDispositionInfo, &info, sizeof(info)) ? ADA_OS_OK : failure();
}

static int publish(handle parent, const char *source, handle h, handle dest, const char *name, int replace) {
    (void)parent; (void)source;
    union { FILE_RENAME_INFO info; BYTE bytes[sizeof(FILE_RENAME_INFO) + NAME_BYTES * sizeof(WCHAR)]; } rename = {0};
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, name, -1, rename.info.FileName, NAME_BYTES);
    if (count <= 1) return ADA_OS_DENIED;
    rename.info.RootDirectory = dest;
    rename.info.ReplaceIfExists = replace != 0;
    rename.info.FileNameLength = (count - 1) * sizeof(WCHAR);
    IO_STATUS_BLOCK block;
    NTSTATUS result = NtSetInformationFile(h, &block, &rename, sizeof(rename), (FILE_INFORMATION_CLASS)10);
    if (result >= 0) return ADA_OS_OK;
    SetLastError(RtlNtStatusToDosError(result));
    return failure();
}

#else

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

typedef int handle;
#define INVALID (-1)
#define dispose close

static int failure(void) {
    switch (errno) {
    case ENOENT: return ADA_OS_MISSING;
    case EEXIST: case ENOTEMPTY: return ADA_OS_EXISTS;
    case EACCES: case EPERM: case ELOOP: case EISDIR: case ENOTDIR: return ADA_OS_DENIED;
    default: return ADA_OS_IO;
    }
}

static int describe(handle h, ada_file_info *info) {
    struct stat item;
    if (fstat(h, &item)) return failure();
    info->directory = S_ISDIR(item.st_mode);
    if (!info->directory && (!S_ISREG(item.st_mode) || item.st_nlink != 1)) return ADA_OS_DENIED;
    info->size = item.st_size;
    info->modified = item.st_mtime;
    return ADA_OS_OK;
}

static handle root_handle(const char *root) {
    if (*root != '/' || strlen(root) > 4096) return INVALID;
    const int flags = O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW;
    handle h = open("/", flags);
    char path[4097], *context;
    strcpy(path, root);
    for (char *part = strtok_r(path, "/", &context); h >= 0 && part; part = strtok_r(NULL, "/", &context)) {
        int next = strcmp(part, ".") && strcmp(part, "..") ? openat(h, part, flags) : INVALID;
        dispose(h);
        h = next;
    }
    return h;
}

static int open_child(handle parent, const char *name, int directory, int create, int modify, handle *out) {
    (void)modify;
    if (!component(name)) return ADA_OS_DENIED;
    int flags = O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK;
    if (directory == 1) {
        if (create && mkdirat(parent, name, 0700)) return failure();
        flags |= O_RDONLY | O_DIRECTORY;
    } else if (create) {
        flags |= O_CREAT | O_EXCL | O_WRONLY;
    } else {
        struct stat st;
        if (fstatat(parent, name, &st, AT_SYMLINK_NOFOLLOW)) return failure();
        if (!S_ISREG(st.st_mode) && !(directory < 0 && S_ISDIR(st.st_mode))) return ADA_OS_DENIED;
        flags |= O_RDONLY;
    }
    handle h = openat(parent, name, flags, 0600);
    if (h < 0) return failure();
    ada_file_info info;
    int err = describe(h, &info);
    if (!err && !directory && info.directory) err = ADA_OS_DENIED;
    if (err) { dispose(h); return err; }
    *out = h;
    return ADA_OS_OK;
}

static int matches(handle parent, const char *name, handle h) {
    struct stat opened, current;
    return !fstat(h, &opened) && !fstatat(parent, name, &current, AT_SYMLINK_NOFOLLOW) &&
           current.st_dev == opened.st_dev && current.st_ino == opened.st_ino;
}

static int discard(handle parent, const char *name, handle h) {
    ada_file_info info;
    if (!matches(parent, name, h) || describe(h, &info)) return ADA_OS_DENIED;
    return unlinkat(parent, name, info.directory ? AT_REMOVEDIR : 0) ? failure() : ADA_OS_OK;
}

static int publish(handle parent, const char *source, handle h, handle dest, const char *name, int replace) {
    if (!matches(parent, source, h)) return ADA_OS_DENIED;
    if (replace) return renameat(parent, source, dest, name) ? failure() : ADA_OS_OK;
#ifdef __APPLE__
    return renameatx_np(parent, source, dest, name, RENAME_EXCL) ? failure() : ADA_OS_OK;
#else
    return renameat2(parent, source, dest, name, RENAME_NOREPLACE) ? failure() : ADA_OS_OK;
#endif
}
#endif

// Empty paths are valid for listing and inspecting the root, never for mutation.
static int walk(const char *root, const char *path, handle *parent, char *leaf) {
    if (strlen(path) >= PATH_BYTES || path[0] == '/' || strstr(path, "//")) return ADA_OS_DENIED;
    handle dir = root_handle(root);
    if (dir == INVALID) return ADA_OS_DENIED;
    const char *slash;
    while ((slash = strchr(path, '/'))) {
        size_t length = (size_t)(slash - path);
        if (!length || length >= NAME_BYTES) { dispose(dir); return ADA_OS_DENIED; }
        char name[NAME_BYTES];
        memcpy(name, path, length);
        name[length] = 0;
        handle next;
        int result = open_child(dir, name, 1, 0, 0, &next);
        dispose(dir);
        if (result) return result;
        dir = next;
        path = slash+1;
    }
    if (*path && !component(path)) { dispose(dir); return ADA_OS_DENIED; }
    *parent = dir;
    strcpy(leaf, path);
    return ADA_OS_OK;
}

static int get_path(const char *root, const char *path, int directory, int create, handle *out) {
    handle dir;
    char name[NAME_BYTES];
    int err = walk(root, path, &dir, name);
    if (err) return err;
    if (!*name && !create && directory != 0) {
        *out = dir;
        return ADA_OS_OK;
    }
    err = open_child(dir, name, directory, create, 0, out);
    dispose(dir);
    return err;
}

int ada_fs_info(const char *root, const char *path, ada_file_info *info) {
    handle h;
    int err = get_path(root, path, -1, 0, &h);
    if (err) return err;
    err = describe(h, info);
    dispose(h);
    return err;
}

int ada_fs_mkdir(const char *root, const char *path) {
    handle h;
    int err = get_path(root, path, 1, 1, &h);
    if (err == ADA_OS_EXISTS) err = get_path(root, path, 1, 0, &h);
    if (!err) dispose(h);
    return err;
}

int ada_fs_list(const char *root, const char *path, uint32_t cursor, uint32_t limit,
                char *names, size_t capacity, uint32_t *count, int *more) {
    handle dir;
    *count = 0;
    *more = 0;
    if (cursor > 100000 || limit > 256 || !limit) return ADA_OS_LIMIT;
    int err = get_path(root, path, 1, 0, &dir);
    if (err) return err;
#ifdef _WIN32
    union { FILE_ID_BOTH_DIR_INFO item; BYTE bytes[16384]; } data;
    FILE_ID_BOTH_DIR_INFO *next = NULL;
#else
    DIR *listing = fdopendir(dir);
    if (!listing) { err = failure(); dispose(dir); return err; }
#endif
    for (unsigned inspected = 0; ; ++inspected) {
        if (inspected > 110000) { err = ADA_OS_LIMIT; break; }
#ifdef _WIN32
        if (!next) {
            if (!GetFileInformationByHandleEx(dir, FileIdBothDirectoryInfo, &data, sizeof(data))) {
                if (GetLastError() != ERROR_NO_MORE_FILES) err = failure();
                break;
            }
            next = &data.item;
        }
        FILE_ID_BOTH_DIR_INFO *entry = next;
        next = entry->NextEntryOffset ? (FILE_ID_BOTH_DIR_INFO *)((BYTE *)entry + entry->NextEntryOffset) : NULL;
        if (entry->FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) continue;
        char name[NAME_BYTES];
        int n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, entry->FileName, entry->FileNameLength / 2,
                                    name, NAME_BYTES-1, NULL, NULL);
        if (!n) continue;
        name[n] = 0;
#else
        errno = 0;
        struct dirent *entry = readdir(listing);
        if (!entry) {
            if (errno) err = failure();
            break;
        }
        const char *name = entry->d_name;
        struct stat st;
        if (fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) || !(S_ISDIR(st.st_mode) || S_ISREG(st.st_mode))) continue;
#endif
        if (!component(name) || !strncmp(name, ".ada-stage-", 11)) continue;
        if (cursor) { cursor--; continue; }
        if (*count == limit) { *more = 1; break; }
        size_t length = strlen(name) + 1;
        if (capacity < length) { err = ADA_OS_LIMIT; break; }
        memcpy(names, name, length);
        capacity -= length;
        names += length;
        (*count)++;
    }
#ifdef _WIN32
    dispose(dir);
#else
    closedir(listing);
#endif
    return err;
}

struct ada_file {
    handle h, parent;
    char name[NAME_BYTES], temporary[NAME_BYTES];
};

#ifndef _WIN32
int ada_fs_descriptor(ada_file *file) {
    return file && file->parent == INVALID ? file->h : -1;
}
#endif

void ada_fs_close(ada_file *file) {
    if (!file) return;
    if (file->parent != INVALID) {
        if (*file->temporary) discard(file->parent, file->temporary, file->h);
        dispose(file->parent);
    }
    dispose(file->h);
    free(file);
}

int ada_fs_read(const char *root, const char *path, uint64_t offset, ada_file **out) {
    handle h;
    *out = NULL;
    int err = get_path(root, path, 0, 0, &h);
    if (err) return err;
    ada_file_info info;
    if (describe(h, &info) || offset > info.size || offset > INT64_MAX) { dispose(h); return ADA_OS_LIMIT; }
#ifdef _WIN32
    LARGE_INTEGER start;
    start.QuadPart = (LONGLONG)offset;
    if (!SetFilePointerEx(h, start, NULL, FILE_BEGIN)) { dispose(h); return ADA_OS_IO; }
#else
    if (lseek(h, (off_t)offset, SEEK_SET) < 0) { dispose(h); return ADA_OS_IO; }
#endif
    ada_file *file = calloc(1, sizeof(*file));
    if (!file) { dispose(h); return ADA_OS_LIMIT; }
    file->h = h;
    file->parent = INVALID;
    *out = file;
    return ADA_OS_OK;
}

int ada_fs_next(ada_file *file, uint8_t *bytes, uint32_t length, uint32_t *read_count) {
    if (!file || file->parent != INVALID) return ADA_OS_DENIED;
#ifdef _WIN32
    DWORD n;
    if (!ReadFile(file->h, bytes, length, &n, NULL)) return failure();
#else
    ssize_t n;
    do { n = read(file->h, bytes, length); } while (n < 0 && errno == EINTR);
    if (n < 0) return failure();
#endif
    *read_count = (uint32_t)n;
    return ADA_OS_OK;
}

int ada_fs_stage(const char *root, const char *path, const char *temporary, ada_file **out) {
    *out = NULL;
    if (strncmp(temporary, ".ada-stage-", 11) || !component(temporary)) return ADA_OS_DENIED;
    ada_file *file = calloc(1, sizeof(*file));
    if (!file) return ADA_OS_LIMIT;
    int err = walk(root, path, &file->parent, file->name);
    if (err) { free(file); return err; }
    if (!*file->name || !strcmp(file->name, temporary)) err = ADA_OS_DENIED;
    if (!err) err = open_child(file->parent, temporary, 0, 1, 1, &file->h);
    if (err) { dispose(file->parent); free(file); return err; }
    strcpy(file->temporary, temporary);
    *out = file;
    return ADA_OS_OK;
}

int ada_fs_append(ada_file *file, const uint8_t *bytes, uint32_t length) {
    if (!file || !*file->temporary) return ADA_OS_DENIED;
    while (length) {
#ifdef _WIN32
        DWORD n;
        if (!WriteFile(file->h, bytes, length, &n, NULL) || !n) return ADA_OS_IO;
#else
        ssize_t n = write(file->h, bytes, length);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return ADA_OS_IO;
#endif
        length -= (uint32_t)n;
        bytes += n;
    }
    return ADA_OS_OK;
}

// A paused transfer can outlive a rename of any ancestor. Reopen the parent
// from the approved root, then compare the directory identities before rename.
static int parent_is_current(const ada_file *file, const char *root, const char *path) {
    handle dir;
    char name[NAME_BYTES];
    if (walk(root, path, &dir, name)) return 0;
#ifdef _WIN32
    BY_HANDLE_FILE_INFORMATION old, now;
    int same = GetFileInformationByHandle(file->parent, &old) && GetFileInformationByHandle(dir, &now) &&
        old.dwVolumeSerialNumber == now.dwVolumeSerialNumber &&
        old.nFileIndexHigh == now.nFileIndexHigh && old.nFileIndexLow == now.nFileIndexLow;
#else
    struct stat old, now;
    int same = !fstat(file->parent, &old) && !fstat(dir, &now) && old.st_dev == now.st_dev && old.st_ino == now.st_ino;
#endif
    dispose(dir);
    return same && !strcmp(file->name, name);
}

int ada_fs_commit(ada_file *file, const char *root, const char *path, int replace) {
    if (!file || !*file->temporary) return ADA_OS_DENIED;
#ifdef _WIN32
    if (!FlushFileBuffers(file->h)) return failure();
#else
    if (fsync(file->h)) return failure();
#endif
    if (replace) {
        handle existing;
        int err = open_child(file->parent, file->name, 0, 0, 0, &existing);
        if (err) return err;
        dispose(existing);
    }
    if (!parent_is_current(file, root, path)) return ADA_OS_DENIED;
    int err = publish(file->parent, file->temporary, file->h, file->parent, file->name, replace);
    if (!err) file->temporary[0] = 0;
    return err;
}

static int mutate(const char *root, const char *path, const char *destination) {
    handle parent, h;
    char name[NAME_BYTES];
    int err = walk(root, path, &parent, name);
    if (err) return err;
    err = open_child(parent, name, -1, 0, 1, &h);
    if (!err) {
        if (destination) {
            handle dest;
            char final[NAME_BYTES];
            err = walk(root, destination, &dest, final);
            if (!err) {
                err = *final ? publish(parent, name, h, dest, final, 0) : ADA_OS_DENIED;
                dispose(dest);
            }
        } else {
            err = discard(parent, name, h);
        }
        dispose(h);
    }
    dispose(parent);
    return err;
}

int ada_fs_move(const char *root, const char *path, const char *destination) { return mutate(root, path, destination); }
int ada_fs_remove(const char *root, const char *path) { return mutate(root, path, NULL); }
