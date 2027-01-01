#define COBJMACROS
#define UNICODE
#define _UNICODE

#include <windows.h>
#include <ole2.h>
#include <shellapi.h>
#include <shlobj.h>
#include <stdlib.h>
#include <string.h>
#include "native.h"

enum {
    redrawInterval = 16,
    formatCount = 3
};

typedef struct {
    char **files;
    int fileCount;
    char *url;
    char *text;
} OwnedContent;

typedef struct DragWindow {
    IDropTarget target;
    struct DragWindow *next;
    HWND window;
    ImpressiveDragListener listener;
    OwnedContent incoming;
    OwnedContent outgoing;
    bool hovered;
    bool accepted;
    bool startPending;
} DragWindow;

typedef struct {
    IDataObject object;
    LONG references;
    const OwnedContent *content;
} DragData;

static DragWindow *dragWindows;
static CLIPFORMAT urlFormat;


static DragWindow *findWindow(void *handle)
{
    DragWindow *drag = dragWindows;

    while (drag && drag->window != handle)
        drag = drag->next;

    return drag;
}


static char *copyText(const char *text)
{
    char *copy = malloc(strlen(text) + 1);
    strcpy(copy, text);
    return copy;
}


static char *toUtf8(const WCHAR *wide)
{
    int length = WideCharToMultiByte(CP_UTF8, 0, wide, -1, NULL, 0, NULL, NULL);
    char *text = calloc(length + 1, 1);
    WideCharToMultiByte(CP_UTF8, 0, wide, -1, text, length, NULL, NULL);
    return text;
}


static WCHAR *toWide(const char *text)
{
    int length = MultiByteToWideChar(CP_UTF8, 0, text, -1, NULL, 0);
    WCHAR *wide = calloc(length + 1, sizeof(WCHAR));
    MultiByteToWideChar(CP_UTF8, 0, text, -1, wide, length);
    return wide;
}


static void clearContent(OwnedContent *content)
{
    for (int index = 0; index < content->fileCount; index++)
        free(content->files[index]);

    free(content->files);
    free(content->url);
    free(content->text);
    *content = (OwnedContent) { 0 };
}


static OwnedContent copyContent(ImpressiveDragContent content)
{
    OwnedContent copy = { 0 };
    copy.files = calloc(content.fileCount + 1, sizeof(char *));
    copy.fileCount = content.fileCount;

    for (int index = 0; index < content.fileCount; index++)
        copy.files[index] = copyText(content.files[index]);

    copy.url = copyText(content.url);
    copy.text = copyText(content.text);
    return copy;
}


static bool hasContent(const OwnedContent *content)
{
    bool hasUrl = content->url && content->url[0];
    bool hasText = content->text && content->text[0];
    return content->fileCount > 0 || hasUrl || hasText;
}


static ImpressiveDragContent sharedContent(const OwnedContent *content)
{
    const char *text = content->fileCount == 0 && content->text ? content->text : "";
    const char *url = content->fileCount == 0 && content->url ? content->url : "";
    return (ImpressiveDragContent) { (const char **)content->files, content->fileCount, url, text };
}


static FORMATETC formatOf(CLIPFORMAT type)
{
    return (FORMATETC) { type, NULL, DVASPECT_CONTENT, -1, TYMED_HGLOBAL };
}


static char *readText(IDataObject *data, CLIPFORMAT type)
{
    STGMEDIUM medium;
    FORMATETC format = formatOf(type);

    if (FAILED(IDataObject_GetData(data, &format, &medium)))
        return NULL;

    const WCHAR *wide = GlobalLock(medium.hGlobal);
    char *text = wide ? toUtf8(wide) : NULL;
    GlobalUnlock(medium.hGlobal);
    ReleaseStgMedium(&medium);
    return text;
}


static char *readPath(HDROP drop, UINT index)
{
    UINT length = DragQueryFileW(drop, index, NULL, 0) + 1;
    WCHAR *wide = calloc(length, sizeof(WCHAR));
    DragQueryFileW(drop, index, wide, length);
    char *path = toUtf8(wide);
    free(wide);
    return path;
}


static void readFiles(IDataObject *data, OwnedContent *content)
{
    STGMEDIUM medium;
    FORMATETC format = formatOf(CF_HDROP);

    if (FAILED(IDataObject_GetData(data, &format, &medium)))
        return;

    HDROP drop = medium.hGlobal;
    content->fileCount = (int)DragQueryFileW(drop, 0xFFFFFFFF, NULL, 0);
    content->files = calloc(content->fileCount + 1, sizeof(char *));

    for (int index = 0; index < content->fileCount; index++)
        content->files[index] = readPath(drop, (UINT)index);

    ReleaseStgMedium(&medium);
}


static void tell(DragWindow *drag, int phase, POINTL place)
{
    POINT point = { place.x, place.y };
    ScreenToClient(drag->window, &point);
    drag->listener(drag->window, phase, point.x, point.y, sharedContent(&drag->incoming));
}


static DWORD effectFor(DragWindow *drag, DWORD allowed)
{
    if (!drag->hovered || !drag->accepted)
        return DROPEFFECT_NONE;

    return allowed & DROPEFFECT_COPY ? DROPEFFECT_COPY : allowed & DROPEFFECT_LINK;
}


static HRESULT STDMETHODCALLTYPE targetQuery(IDropTarget *self, REFIID type, void **result)
{
    bool known = IsEqualIID(type, &IID_IUnknown) || IsEqualIID(type, &IID_IDropTarget);
    *result = known ? self : NULL;
    return known ? S_OK : E_NOINTERFACE;
}


static ULONG STDMETHODCALLTYPE targetAddReference(IDropTarget *self)
{
    return 1;
}


static ULONG STDMETHODCALLTYPE targetRelease(IDropTarget *self)
{
    return 1;
}


static HRESULT STDMETHODCALLTYPE targetOver(IDropTarget *self, DWORD keys, POINTL place, DWORD *effect)
{
    DragWindow *drag = (DragWindow *)self;

    if (drag->hovered)
        tell(drag, dragMovePhase, place);

    *effect = effectFor(drag, *effect);
    return S_OK;
}


static HRESULT STDMETHODCALLTYPE targetEnter(
    IDropTarget *self, IDataObject *data, DWORD keys, POINTL place, DWORD *effect
)
{
    DragWindow *drag = (DragWindow *)self;
    clearContent(&drag->incoming);
    readFiles(data, &drag->incoming);
    drag->incoming.url = readText(data, urlFormat);
    drag->incoming.text = readText(data, CF_UNICODETEXT);
    drag->hovered = hasContent(&drag->incoming);
    drag->accepted = true;
    return targetOver(self, keys, place, effect);
}


static HRESULT STDMETHODCALLTYPE targetLeave(IDropTarget *self)
{
    DragWindow *drag = (DragWindow *)self;

    if (drag->hovered)
        tell(drag, dragLeavePhase, (POINTL) { 0 });

    drag->hovered = false;
    clearContent(&drag->incoming);
    return S_OK;
}


static HRESULT STDMETHODCALLTYPE targetDrop(
    IDropTarget *self, IDataObject *data, DWORD keys, POINTL place, DWORD *effect
)
{
    DragWindow *drag = (DragWindow *)self;

    if (drag->hovered)
        tell(drag, dragReleasePhase, place);

    *effect = effectFor(drag, *effect);
    drag->hovered = false;
    clearContent(&drag->incoming);
    return S_OK;
}


static IDropTargetVtbl targetMethods = {
    targetQuery,
    targetAddReference,
    targetRelease,
    targetEnter,
    targetOver,
    targetLeave,
    targetDrop
};


static HRESULT STDMETHODCALLTYPE sourceQuery(IDropSource *self, REFIID type, void **result)
{
    bool known = IsEqualIID(type, &IID_IUnknown) || IsEqualIID(type, &IID_IDropSource);
    *result = known ? self : NULL;
    return known ? S_OK : E_NOINTERFACE;
}


static ULONG STDMETHODCALLTYPE sourceAddReference(IDropSource *self)
{
    return 1;
}


static ULONG STDMETHODCALLTYPE sourceRelease(IDropSource *self)
{
    return 1;
}


static HRESULT STDMETHODCALLTYPE sourceContinue(IDropSource *self, BOOL escape, DWORD keys)
{
    if (escape)
        return DRAGDROP_S_CANCEL;

    return keys & MK_LBUTTON ? S_OK : DRAGDROP_S_DROP;
}


static HRESULT STDMETHODCALLTYPE sourceFeedback(IDropSource *self, DWORD effect)
{
    return DRAGDROP_S_USEDEFAULTCURSORS;
}


static IDropSourceVtbl sourceMethods = {
    sourceQuery,
    sourceAddReference,
    sourceRelease,
    sourceContinue,
    sourceFeedback
};


static HRESULT STDMETHODCALLTYPE dataQuery(IDataObject *self, REFIID type, void **result)
{
    bool known = IsEqualIID(type, &IID_IUnknown) || IsEqualIID(type, &IID_IDataObject);
    *result = known ? self : NULL;

    if (!known)
        return E_NOINTERFACE;

    IDataObject_AddRef(self);
    return S_OK;
}


static ULONG STDMETHODCALLTYPE dataAddReference(IDataObject *self)
{
    return InterlockedIncrement(&((DragData *)self)->references);
}


static ULONG STDMETHODCALLTYPE dataRelease(IDataObject *self)
{
    LONG references = InterlockedDecrement(&((DragData *)self)->references);

    if (references == 0)
        free(self);

    return references;
}


static int offeredFormats(const OwnedContent *content, FORMATETC formats[formatCount])
{
    int count = 0;

    if (content->fileCount > 0) {
        formats[count++] = formatOf(CF_HDROP);
        return count;
    }

    if (content->url[0])
        formats[count++] = formatOf(urlFormat);

    formats[count++] = formatOf(CF_UNICODETEXT);
    return count;
}


static HRESULT STDMETHODCALLTYPE dataQueryFormat(IDataObject *self, FORMATETC *wanted)
{
    FORMATETC formats[formatCount];
    const OwnedContent *content = ((DragData *)self)->content;
    int count = content ? offeredFormats(content, formats) : 0;

    for (int index = 0; index < count; index++) {
        if (formats[index].cfFormat == wanted->cfFormat && wanted->tymed & TYMED_HGLOBAL)
            return S_OK;
    }

    return DV_E_FORMATETC;
}


static HGLOBAL writeText(const char *text)
{
    WCHAR *wide = toWide(text);
    size_t size = (wcslen(wide) + 1) * sizeof(WCHAR);
    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, size);
    memcpy(GlobalLock(memory), wide, size);
    GlobalUnlock(memory);
    free(wide);
    return memory;
}


static WCHAR *writePath(WCHAR *end, const char *path)
{
    WCHAR *wide = toWide(path);

    for (WCHAR *character = wide; *character; character++)
        *end++ = *character == L'/' ? L'\\' : *character;

    *end++ = 0;
    free(wide);
    return end;
}


static HGLOBAL writeFiles(const OwnedContent *content)
{
    size_t length = 1;

    for (int index = 0; index < content->fileCount; index++)
        length += strlen(content->files[index]) + 1;

    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, sizeof(DROPFILES) + length * sizeof(WCHAR));
    DROPFILES *drop = GlobalLock(memory);
    WCHAR *end = (WCHAR *)(drop + 1);
    drop->pFiles = sizeof(DROPFILES);
    drop->fWide = TRUE;

    for (int index = 0; index < content->fileCount; index++)
        end = writePath(end, content->files[index]);

    GlobalUnlock(memory);
    return memory;
}


static HRESULT STDMETHODCALLTYPE dataGet(IDataObject *self, FORMATETC *wanted, STGMEDIUM *medium)
{
    const OwnedContent *content = ((DragData *)self)->content;
    HRESULT offered = dataQueryFormat(self, wanted);

    if (offered != S_OK)
        return offered;

    *medium = (STGMEDIUM) { .tymed = TYMED_HGLOBAL };

    if (wanted->cfFormat == CF_HDROP)
        medium->hGlobal = writeFiles(content);
    else if (wanted->cfFormat == urlFormat || !content->text[0])
        medium->hGlobal = writeText(content->url);
    else
        medium->hGlobal = writeText(content->text);

    return S_OK;
}


static HRESULT STDMETHODCALLTYPE dataGetHere(IDataObject *self, FORMATETC *wanted, STGMEDIUM *medium)
{
    return E_NOTIMPL;
}


static HRESULT STDMETHODCALLTYPE dataCanonical(IDataObject *self, FORMATETC *wanted, FORMATETC *result)
{
    result->ptd = NULL;
    return E_NOTIMPL;
}


static HRESULT STDMETHODCALLTYPE dataSet(IDataObject *self, FORMATETC *format, STGMEDIUM *medium, BOOL release)
{
    return E_NOTIMPL;
}


static HRESULT STDMETHODCALLTYPE dataEnumerate(IDataObject *self, DWORD direction, IEnumFORMATETC **result)
{
    FORMATETC formats[formatCount];
    const OwnedContent *content = ((DragData *)self)->content;
    *result = NULL;

    if (direction != DATADIR_GET || !content)
        return E_NOTIMPL;

    return SHCreateStdEnumFmtEtc((UINT)offeredFormats(content, formats), formats, result);
}


static HRESULT STDMETHODCALLTYPE dataAdvise(
    IDataObject *self, FORMATETC *format, DWORD flags, IAdviseSink *sink, DWORD *result
)
{
    return OLE_E_ADVISENOTSUPPORTED;
}


static HRESULT STDMETHODCALLTYPE dataUnadvise(IDataObject *self, DWORD advice)
{
    return OLE_E_ADVISENOTSUPPORTED;
}


static HRESULT STDMETHODCALLTYPE dataEnumerateAdvice(IDataObject *self, IEnumSTATDATA **result)
{
    return OLE_E_ADVISENOTSUPPORTED;
}


static IDataObjectVtbl dataMethods = {
    dataQuery,
    dataAddReference,
    dataRelease,
    dataGet,
    dataGetHere,
    dataQueryFormat,
    dataCanonical,
    dataSet,
    dataEnumerate,
    dataAdvise,
    dataUnadvise,
    dataEnumerateAdvice
};


static void CALLBACK redraw(HWND window, UINT message, UINT_PTR timer, DWORD time)
{
    for (DragWindow *drag = dragWindows; drag; drag = drag->next)
        InvalidateRect(drag->window, NULL, FALSE);
}


static void releaseButton(HWND window)
{
    POINT point;
    GetCursorPos(&point);
    ScreenToClient(window, &point);
    PostMessageW(window, WM_LBUTTONUP, 0, MAKELPARAM(point.x, point.y));
}


static void runDrag(DragWindow *drag)
{
    DWORD effect = DROPEFFECT_NONE;
    IDropSource source = { &sourceMethods };
    DragData *data = calloc(1, sizeof(DragData));
    data->object.lpVtbl = &dataMethods;
    data->references = 1;
    data->content = &drag->outgoing;
    UINT_PTR timer = SetTimer(NULL, 0, redrawInterval, redraw);
    DoDragDrop(&data->object, &source, DROPEFFECT_COPY | DROPEFFECT_LINK, &effect);
    KillTimer(NULL, timer);
    data->content = NULL;
    IDataObject_Release(&data->object);
    clearContent(&drag->outgoing);
    releaseButton(drag->window);
}


void impressiveDragAttach(void *display, void *window, ImpressiveDragListener listener)
{
    if (findWindow(window))
        return;

    if (!dragWindows) {
        OleInitialize(NULL);
        urlFormat = (CLIPFORMAT)RegisterClipboardFormatW(L"UniformResourceLocatorW");
    }

    DragWindow *drag = calloc(1, sizeof(DragWindow));
    drag->target.lpVtbl = &targetMethods;
    drag->next = dragWindows;
    drag->window = window;
    drag->listener = listener;
    dragWindows = drag;
    DragAcceptFiles(window, FALSE);
    RegisterDragDrop(window, &drag->target);
}


void impressiveDragPoll(void *window)
{
    DragWindow *drag = findWindow(window);

    if (!drag || !drag->startPending)
        return;

    drag->startPending = false;
    runDrag(drag);
}


void impressiveDragAnswer(void *window, bool accepted)
{
    DragWindow *drag = findWindow(window);

    if (drag)
        drag->accepted = accepted;
}


bool impressiveDragStart(void *window, ImpressiveDragContent content)
{
    DragWindow *drag = findWindow(window);
    bool held = GetKeyState(VK_LBUTTON) < 0;

    if (!drag || drag->startPending || !held)
        return false;

    clearContent(&drag->outgoing);
    drag->outgoing = copyContent(content);
    drag->startPending = true;
    return true;
}
