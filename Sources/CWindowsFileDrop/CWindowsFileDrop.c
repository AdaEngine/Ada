#include "CWindowsFileDrop.h"

#ifdef _WIN32
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#if !defined(_WIN32_WINNT) || _WIN32_WINNT < 0x0A00
#undef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <ole2.h>
#include <shellapi.h>
#include <stdlib.h>

typedef struct FileDropTarget {
    IDropTarget base;
    ULONG references;
    HWND window;
    DWORD dragWindow;
    void *context;
    AdaWindowsFileDropCallback callback;
    void (*releaseContext)(void *);
    BOOL hasFiles;
} FileDropTarget;

static const wchar_t propertyName[] = L"AdaEngine.NativeFileDrop";

static HRESULT STDMETHODCALLTYPE queryInterface(IDropTarget *base, REFIID type, void **object) {
    if (!object) {
        return E_POINTER;
    }
    *object = NULL;
    if (!IsEqualIID(type, &IID_IUnknown) && !IsEqualIID(type, &IID_IDropTarget)) {
        return E_NOINTERFACE;
    }
    *object = base;
    IDropTarget_AddRef(base);
    return S_OK;
}

static ULONG STDMETHODCALLTYPE addRef(IDropTarget *base) {
    return ++((FileDropTarget *)base)->references;
}

static ULONG STDMETHODCALLTYPE release(IDropTarget *base) {
    FileDropTarget *target = (FileDropTarget *)base;
    ULONG remaining = --target->references;
    if (remaining == 0) {
        target->releaseContext(target->context);
        free(target);
    }
    return remaining;
}

static BOOL receiveGlobalData(IDataObject *object, CLIPFORMAT type, STGMEDIUM *medium) {
    FORMATETC format = {type, NULL, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    if (!object || FAILED(IDataObject_GetData(object, &format, medium))) {
        return FALSE;
    }
    if (medium->tymed != TYMED_HGLOBAL || !medium->hGlobal) {
        ReleaseStgMedium(medium);
        return FALSE;
    }
    return TRUE;
}

static DWORD shellDragWindow(IDataObject *object) {
    CLIPFORMAT format = (CLIPFORMAT)RegisterClipboardFormatW(L"DragWindow");
    STGMEDIUM medium = {0};
    DWORD window = 0;
    if (format && receiveGlobalData(object, format, &medium)) {
        if (GlobalSize(medium.hGlobal) >= sizeof(window)) {
            const DWORD *value = GlobalLock(medium.hGlobal);
            if (value) {
                window = *value;
                GlobalUnlock(medium.hGlobal);
            }
        }
        ReleaseStgMedium(&medium);
    }
    return window;
}

static void offer(
    FileDropTarget *target, AdaWindowsFileDropPhase phase, POINTL screenPoint, HGLOBAL files, DWORD *effect
) {
    POINT clientPoint = {screenPoint.x, screenPoint.y};
    BOOL inClient = ScreenToClient(target->window, &clientPoint);
    UINT dpi = GetDpiForWindow(target->window);
    float scale = dpi > 96 ? dpi / 96.0f : 1.0f;
    BOOL canCopy = inClient && target->hasFiles && (*effect & DROPEFFECT_COPY);
    BOOL accepted = target->callback(
        target->context, phase, clientPoint.x / scale, clientPoint.y / scale, files, canCopy
    );
    *effect = canCopy && accepted ? DROPEFFECT_COPY : DROPEFFECT_NONE;
}

static HRESULT STDMETHODCALLTYPE dragEnter(
    IDropTarget *base, IDataObject *object, DWORD keys, POINTL point, DWORD *effect
) {
    (void)keys;
    FileDropTarget *target = (FileDropTarget *)base;
    DWORD dragWindow = shellDragWindow(object);
    if (dragWindow && dragWindow == target->dragWindow) {
        offer(target, AdaWindowsFileDropMove, point, NULL, effect);
        return S_OK;
    }
    target->dragWindow = dragWindow;

    STGMEDIUM medium = {0};
    target->hasFiles = receiveGlobalData(object, CF_HDROP, &medium);
    offer(target, AdaWindowsFileDropEnter, point, target->hasFiles ? medium.hGlobal : NULL, effect);
    if (target->hasFiles) {
        ReleaseStgMedium(&medium);
    }
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE dragOver(IDropTarget *base, DWORD keys, POINTL point, DWORD *effect) {
    (void)keys;
    offer((FileDropTarget *)base, AdaWindowsFileDropMove, point, NULL, effect);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE dragLeave(IDropTarget *base) {
    FileDropTarget *target = (FileDropTarget *)base;
    // The Shell's drag-image window identifies re-entry without retaining its data object.
    target->callback(target->context, AdaWindowsFileDropLeave, 0, 0, NULL, FALSE);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE drop(
    IDropTarget *base, IDataObject *object, DWORD keys, POINTL point, DWORD *effect
) {
    (void)keys;
    FileDropTarget *target = (FileDropTarget *)base;
    STGMEDIUM medium = {0};
    target->hasFiles = target->hasFiles && (*effect & DROPEFFECT_COPY) && receiveGlobalData(object, CF_HDROP, &medium);
    offer(target, AdaWindowsFileDropCommit, point, target->hasFiles ? medium.hGlobal : NULL, effect);
    if (target->hasFiles) {
        ReleaseStgMedium(&medium);
    }
    target->dragWindow = 0;
    target->hasFiles = FALSE;
    return S_OK;
}

static IDropTargetVtbl fileDropMethods = {
    queryInterface, addRef, release, dragEnter, dragOver, dragLeave, drop
};

int32_t adaWindowsRegisterFileDrop(
    void *window, void *context, AdaWindowsFileDropCallback callback, void (*releaseContext)(void *)
) {
    if (GetPropW(window, propertyName) || FAILED(OleInitialize(NULL))) {
        releaseContext(context);
        return FALSE;
    }
    FileDropTarget *target = calloc(1, sizeof(*target));
    if (!target) {
        releaseContext(context);
        OleUninitialize();
        return FALSE;
    }
    target->base.lpVtbl = &fileDropMethods;
    target->references = 1;
    target->window = window;
    target->context = context;
    target->callback = callback;
    target->releaseContext = releaseContext;
    if (!SetPropW(window, propertyName, target) || FAILED(RegisterDragDrop(window, &target->base))) {
        RemovePropW(window, propertyName);
        IDropTarget_Release(&target->base);
        OleUninitialize();
        return FALSE;
    }
    return TRUE;
}

void adaWindowsRevokeFileDrop(void *window) {
    FileDropTarget *target = RemovePropW(window, propertyName);
    if (target) {
        RevokeDragDrop(window);
        IDropTarget_Release(&target->base);
        OleUninitialize();
    }
}

uint32_t adaWindowsFileDropCount(void *files) {
    return DragQueryFileW(files, UINT32_MAX, NULL, 0);
}

uint32_t adaWindowsFileDropPath(void *files, uint32_t index, uint16_t *path, uint32_t capacity) {
    return DragQueryFileW(files, index, (LPWSTR)path, capacity);
}
#endif
