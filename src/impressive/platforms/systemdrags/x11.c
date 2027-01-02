#define _GNU_SOURCE

#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xlibint.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <stdint.h>
#include <time.h>
#include "urilist.h"

enum {
    dndVersion = 5,
    enterTypes = 3,
    previewOffset = 16,
    previewPadding = 6,
    previewLength = 60,
    replyTimeout = 3
};

typedef struct {
    Atom aware, proxy, typeList, selection, actionCopy;
    Atom enter, position, status, leave, drop, finished;
    Atom uriList, mozUrl, utf8Text, utf8String, plainText, incremental, targets, data;
} Atoms;

typedef struct {
    Window source;
    int version;
    Atom wanted[2];
    int wantedCount;
    int received;
    bool requested;
    bool loaded;
    bool told;
    bool accepted;
    bool replyPending;
    bool replyLate;
    bool dropPending;
    bool incremental;
    char *chunks;
    size_t chunksLength;
    double x, y;
    OwnedContent content;
} Incoming;

typedef struct {
    bool active;
    bool released;
    bool dropped;
    bool accepted;
    bool waiting;
    bool moved;
    Window target;
    Window receiver;
    int version;
    int x, y;
    time_t deadline;
    Window preview;
    OwnedContent content;
} Outgoing;

typedef Bool (*EventReader)(Display *display, XEvent *event, xEvent *wire);

typedef struct DragWindow {
    struct DragWindow *next;
    void *handle;
    Window window;
    Display *display;
    Display *toolkit;
    EventReader toolkitReader;
    XClientMessageEvent *messages;
    int messageCount;
    Window messenger;
    Atoms atoms;
    ImpressiveDragListener listener;
    Incoming incoming;
    Outgoing outgoing;
} DragWindow;

static DragWindow *dragWindows;
static XErrorHandler previousErrorHandler;


static DragWindow *findWindow(void *handle)
{
    DragWindow *drag = dragWindows;

    while (drag && drag->handle != handle)
        drag = drag->next;

    return drag;
}


static int onError(Display *display, XErrorEvent *error)
{
    for (DragWindow *drag = dragWindows; drag; drag = drag->next) {
        if (drag->display == display)
            return 0;
    }

    return previousErrorHandler ? previousErrorHandler(display, error) : 0;
}


static Atoms loadAtoms(Display *display)
{
    return (Atoms) {
        .aware = XInternAtom(display, "XdndAware", False),
        .proxy = XInternAtom(display, "XdndProxy", False),
        .typeList = XInternAtom(display, "XdndTypeList", False),
        .selection = XInternAtom(display, "XdndSelection", False),
        .actionCopy = XInternAtom(display, "XdndActionCopy", False),
        .enter = XInternAtom(display, "XdndEnter", False),
        .position = XInternAtom(display, "XdndPosition", False),
        .status = XInternAtom(display, "XdndStatus", False),
        .leave = XInternAtom(display, "XdndLeave", False),
        .drop = XInternAtom(display, "XdndDrop", False),
        .finished = XInternAtom(display, "XdndFinished", False),
        .uriList = XInternAtom(display, "text/uri-list", False),
        .mozUrl = XInternAtom(display, "text/x-moz-url", False),
        .utf8Text = XInternAtom(display, "text/plain;charset=utf-8", False),
        .utf8String = XInternAtom(display, "UTF8_STRING", False),
        .plainText = XInternAtom(display, "text/plain", False),
        .incremental = XInternAtom(display, "INCR", False),
        .targets = XInternAtom(display, "TARGETS", False),
        .data = XInternAtom(display, "IMPRESSIVE_DRAG_DATA", False)
    };
}


static unsigned long readProperty(DragWindow *drag, Window window, Atom property, Atom *type, unsigned char **data)
{
    int format = 0;
    unsigned long count = 0, remaining = 0;
    *data = NULL;
    *type = None;
    XGetWindowProperty(
        drag->display, window, property, 0, INT32_MAX / 4, False, AnyPropertyType,
        type, &format, &count, &remaining, data
    );
    return *data ? count : 0;
}


static long readNumber(DragWindow *drag, Window window, Atom property)
{
    Atom type;
    unsigned char *data;
    unsigned long count = readProperty(drag, window, property, &type, &data);
    long number = count > 0 ? *(long *)data : 0;

    if (data)
        XFree(data);

    return number;
}


static void sendMessage(DragWindow *drag, Window receiver, Window window, Atom type, const long data[5])
{
    XEvent event = { .xclient = { .type = ClientMessage, .window = window, .message_type = type, .format = 32 } };
    memcpy(event.xclient.data.l, data, sizeof(long) * 5);
    XSendEvent(drag->display, receiver, False, NoEventMask, &event);
}


static void tell(DragWindow *drag, int phase)
{
    Incoming *incoming = &drag->incoming;
    ImpressiveDragContent content = sharedContent(&incoming->content);
    drag->listener(drag->handle, phase, incoming->x, incoming->y, content);
}


static void resetIncoming(Incoming *incoming)
{
    clearContent(&incoming->content);
    free(incoming->chunks);
    *incoming = (Incoming) { 0 };
}


static void addWanted(Incoming *incoming, const Atom *types, unsigned long count, const Atom *choices, int choiceCount)
{
    for (int choice = 0; choice < choiceCount; choice++) {
        for (unsigned long index = 0; index < count; index++) {
            if (types[index] == choices[choice]) {
                incoming->wanted[incoming->wantedCount++] = choices[choice];
                return;
            }
        }
    }
}


static void chooseTypes(DragWindow *drag, const Atom *types, unsigned long count)
{
    const Atom uris[] = { drag->atoms.uriList, drag->atoms.mozUrl };
    const Atom texts[] = { drag->atoms.utf8Text, drag->atoms.utf8String, drag->atoms.plainText };
    addWanted(&drag->incoming, types, count, uris, 2);
    addWanted(&drag->incoming, types, count, texts, 3);
}


static void onEnter(DragWindow *drag, const long *data)
{
    Incoming *incoming = &drag->incoming;
    resetIncoming(incoming);
    incoming->source = (Window)data[0];
    incoming->version = (int)((data[1] >> 24) & 0xff);
    incoming->accepted = true;

    if ((data[1] & 1) == 0) {
        chooseTypes(drag, (const Atom *)&data[2], enterTypes);
        return;
    }

    Atom type;
    unsigned char *types;
    unsigned long count = readProperty(drag, incoming->source, drag->atoms.typeList, &type, &types);
    chooseTypes(drag, (const Atom *)types, count);

    if (types)
        XFree(types);
}


static void sendStatus(DragWindow *drag)
{
    Incoming *incoming = &drag->incoming;
    bool accepted = incoming->accepted && incoming->wantedCount > 0;
    long action = accepted ? (long)drag->atoms.actionCopy : None;
    const long data[5] = { (long)drag->window, (accepted ? 1 : 0) | 2, 0, 0, action };
    sendMessage(drag, incoming->source, incoming->source, drag->atoms.status, data);
    incoming->replyPending = false;
}


static void request(DragWindow *drag, Time time)
{
    Atom type = drag->incoming.wanted[drag->incoming.received];
    XConvertSelection(drag->display, drag->atoms.selection, type, drag->atoms.data, drag->messenger, time);
}


static void tellMove(DragWindow *drag)
{
    if (!drag->incoming.loaded || !hasContent(&drag->incoming.content))
        return;

    drag->incoming.told = true;
    tell(drag, dragMovePhase);
}


static void onPosition(DragWindow *drag, const long *data)
{
    Incoming *incoming = &drag->incoming;

    if (incoming->source != (Window)data[0])
        return;

    int x, y;
    Window child;
    int rootX = (int)((data[2] >> 16) & 0xffff);
    int rootY = (int)(data[2] & 0xffff);
    Window root = DefaultRootWindow(drag->display);
    XTranslateCoordinates(drag->display, root, drag->window, rootX, rootY, &x, &y, &child);
    incoming->x = x;
    incoming->y = y;
    incoming->replyPending = true;
    incoming->replyLate = false;

    if (!incoming->requested && incoming->wantedCount > 0) {
        incoming->requested = true;
        request(drag, (Time)data[3]);
    }

    tellMove(drag);
}


static void onLeave(DragWindow *drag, const long *data)
{
    if (drag->incoming.source != (Window)data[0])
        return;

    if (drag->incoming.told)
        tell(drag, dragLeavePhase);

    resetIncoming(&drag->incoming);
}


static void finishDrop(DragWindow *drag)
{
    Incoming *incoming = &drag->incoming;
    bool received = hasContent(&incoming->content);

    if (received)
        tell(drag, dragReleasePhase);

    long action = received ? (long)drag->atoms.actionCopy : None;
    const long data[5] = { (long)drag->window, received, action };
    sendMessage(drag, incoming->source, incoming->source, drag->atoms.finished, data);
    resetIncoming(incoming);
}


static void onDrop(DragWindow *drag, const long *data)
{
    Incoming *incoming = &drag->incoming;

    if (incoming->source != (Window)data[0])
        return;

    bool loading = incoming->requested && !incoming->loaded;
    incoming->dropPending = loading;

    if (!loading)
        finishDrop(drag);
}


static void storeContent(DragWindow *drag, Atom type, const char *data, size_t length)
{
    OwnedContent *content = &drag->incoming.content;

    if (type == drag->atoms.mozUrl) {
        readMozUrl(content, data, length);
        return;
    }

    char *text = strndup(data ? data : "", length);

    if (type == drag->atoms.uriList) {
        readUriList(content, text);
        free(text);
    } else {
        free(content->text);
        content->text = text;
    }
}


static void store(DragWindow *drag, const char *data, size_t length)
{
    Incoming *incoming = &drag->incoming;
    storeContent(drag, incoming->wanted[incoming->received], data, length);
    incoming->received++;

    if (incoming->received < incoming->wantedCount) {
        request(drag, CurrentTime);
        return;
    }

    incoming->loaded = true;

    if (incoming->dropPending)
        finishDrop(drag);
    else
        tellMove(drag);
}


static void onSelection(DragWindow *drag, const XSelectionEvent *event)
{
    Incoming *incoming = &drag->incoming;
    bool refused = event->property == None;

    if (!incoming->requested || incoming->loaded)
        return;

    if (event->target != incoming->wanted[incoming->received] && !(refused && event->target == None))
        return;

    if (refused) {
        store(drag, "", 0);
        return;
    }

    Atom type;
    unsigned char *data;
    unsigned long length = readProperty(drag, drag->messenger, drag->atoms.data, &type, &data);
    incoming->incremental = type == drag->atoms.incremental;
    XDeleteProperty(drag->display, drag->messenger, drag->atoms.data);

    if (!incoming->incremental)
        store(drag, (const char *)data, length);

    if (data)
        XFree(data);
}


static void finishChunks(DragWindow *drag)
{
    Incoming *incoming = &drag->incoming;
    char *chunks = incoming->chunks;
    size_t length = incoming->chunksLength;
    incoming->chunks = NULL;
    incoming->chunksLength = 0;
    incoming->incremental = false;
    store(drag, chunks, length);
    free(chunks);
}


static void onChunk(DragWindow *drag, const XPropertyEvent *event)
{
    Incoming *incoming = &drag->incoming;

    if (!incoming->incremental || event->atom != drag->atoms.data || event->state != PropertyNewValue)
        return;

    Atom type;
    unsigned char *data;
    unsigned long length = readProperty(drag, drag->messenger, drag->atoms.data, &type, &data);
    XDeleteProperty(drag->display, drag->messenger, drag->atoms.data);

    if (length > 0) {
        incoming->chunks = realloc(incoming->chunks, incoming->chunksLength + length);
        memcpy(incoming->chunks + incoming->chunksLength, data, length);
        incoming->chunksLength += length;
    } else {
        finishChunks(drag);
    }

    if (data)
        XFree(data);
}


static int offeredTypes(DragWindow *drag, Atom types[4])
{
    const OwnedContent *content = &drag->outgoing.content;
    int count = 0;

    if (offersUris(content))
        types[count++] = drag->atoms.uriList;

    if (!offersText(content))
        return count;

    types[count++] = drag->atoms.utf8Text;
    types[count++] = drag->atoms.utf8String;
    types[count++] = drag->atoms.plainText;
    return count;
}


static bool isOffered(DragWindow *drag, Atom type)
{
    Atom types[4];
    int count = offeredTypes(drag, types);

    for (int index = 0; index < count; index++) {
        if (types[index] == type)
            return true;
    }

    return false;
}


static void writeData(DragWindow *drag, Window requestor, Atom property, Atom type)
{
    const OwnedContent *content = &drag->outgoing.content;
    char *data = type == drag->atoms.uriList ? writeUriList(content) : copyText(plainText(content));
    const unsigned char *bytes = (const unsigned char *)data;
    XChangeProperty(drag->display, requestor, property, type, 8, PropModeReplace, bytes, (int)strlen(data));
    free(data);
}


static void writeTargets(DragWindow *drag, Window requestor, Atom property)
{
    Atom types[4];
    int count = offeredTypes(drag, types);
    const unsigned char *bytes = (const unsigned char *)types;
    XChangeProperty(drag->display, requestor, property, XA_ATOM, 32, PropModeReplace, bytes, count);
}


static void onRequest(DragWindow *drag, const XSelectionRequestEvent *event)
{
    XEvent reply = { .xselection = {
        .type = SelectionNotify,
        .requestor = event->requestor,
        .selection = event->selection,
        .target = event->target,
        .property = event->property,
        .time = event->time
    } };
    bool served = drag->outgoing.active && event->selection == drag->atoms.selection;

    if (served && event->target == drag->atoms.targets)
        writeTargets(drag, event->requestor, event->property);
    else if (served && isOffered(drag, event->target))
        writeData(drag, event->requestor, event->property, event->target);
    else
        reply.xselection.property = None;

    XSendEvent(drag->display, event->requestor, False, NoEventMask, &reply);
}


static void endOutgoing(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;

    if (outgoing->preview)
        XDestroyWindow(drag->display, outgoing->preview);

    clearContent(&outgoing->content);
    *outgoing = (Outgoing) { 0 };
    XSetSelectionOwner(drag->display, drag->atoms.selection, None, CurrentTime);
}


static void sendLeave(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;
    const long data[5] = { (long)drag->messenger };

    if (outgoing->target)
        sendMessage(drag, outgoing->receiver, outgoing->target, drag->atoms.leave, data);

    outgoing->target = None;
    outgoing->accepted = false;
    outgoing->waiting = false;
}


static void sendEnter(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;
    Atom types[4] = { None };
    int count = offeredTypes(drag, types);
    long flags = ((long)outgoing->version << 24) | (count > enterTypes);
    const long data[5] = { (long)drag->messenger, flags, (long)types[0], (long)types[1], (long)types[2] };
    sendMessage(drag, outgoing->receiver, outgoing->target, drag->atoms.enter, data);
}


static void sendPosition(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;
    long place = ((long)outgoing->x << 16) | outgoing->y;
    const long data[5] = { (long)drag->messenger, 0, place, CurrentTime, (long)drag->atoms.actionCopy };
    sendMessage(drag, outgoing->receiver, outgoing->target, drag->atoms.position, data);
    outgoing->waiting = true;
    outgoing->moved = false;
}


static void sendDrop(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;
    const long data[5] = { (long)drag->messenger, 0, CurrentTime };
    sendMessage(drag, outgoing->receiver, outgoing->target, drag->atoms.drop, data);
    outgoing->dropped = true;
}


static void settleRelease(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;

    if (!outgoing->released || outgoing->dropped || outgoing->waiting)
        return;

    if (outgoing->moved && outgoing->target) {
        sendPosition(drag);
        return;
    }

    if (outgoing->accepted) {
        sendDrop(drag);
        return;
    }

    sendLeave(drag);
    endOutgoing(drag);
}


static void onStatus(DragWindow *drag, const long *data)
{
    Outgoing *outgoing = &drag->outgoing;

    if (!outgoing->active || outgoing->target != (Window)data[0])
        return;

    outgoing->waiting = false;
    outgoing->accepted = data[1] & 1;
}


static void onFinished(DragWindow *drag, const long *data)
{
    if (drag->outgoing.dropped && drag->outgoing.target == (Window)data[0])
        endOutgoing(drag);
}


static void onMessage(DragWindow *drag, const XClientMessageEvent *message)
{
    const Atoms *atoms = &drag->atoms;
    const long *data = message->data.l;

    if (message->message_type == atoms->enter)
        onEnter(drag, data);
    else if (message->message_type == atoms->position)
        onPosition(drag, data);
    else if (message->message_type == atoms->leave)
        onLeave(drag, data);
    else if (message->message_type == atoms->drop)
        onDrop(drag, data);
    else if (message->message_type == atoms->status)
        onStatus(drag, data);
    else if (message->message_type == atoms->finished)
        onFinished(drag, data);
}


static bool isDragMessage(const Atoms *atoms, Atom type)
{
    const Atom types[] = { atoms->enter, atoms->position, atoms->leave, atoms->drop, atoms->status, atoms->finished };
    int count = sizeof(types) / sizeof(types[0]);

    for (int index = 0; index < count; index++) {
        if (types[index] == type)
            return true;
    }

    return false;
}


static void keepMessage(DragWindow *drag, const XClientMessageEvent *message)
{
    drag->messages = realloc(drag->messages, (drag->messageCount + 1) * sizeof(XClientMessageEvent));
    drag->messages[drag->messageCount++] = *message;
}


static EventReader readerOf(Display *toolkit)
{
    DragWindow *drag = dragWindows;

    while (drag && drag->toolkit != toolkit)
        drag = drag->next;

    return drag ? drag->toolkitReader : NULL;
}


static Bool readToolkitMessage(Display *toolkit, XEvent *event, xEvent *wire)
{
    Bool queued = readerOf(toolkit)(toolkit, event, wire);
    DragWindow *drag = findWindow((void *)(uintptr_t)event->xclient.window);

    if (!drag || !isDragMessage(&drag->atoms, event->xclient.message_type))
        return queued;

    keepMessage(drag, &event->xclient);
    return False;
}


static void interceptMessages(DragWindow *drag, Display *toolkit)
{
    EventReader reader = XESetWireToEvent(toolkit, ClientMessage, readToolkitMessage);
    drag->toolkitReader = reader == readToolkitMessage ? readerOf(toolkit) : reader;
    drag->toolkit = toolkit;
}


static void onToolkitMessages(DragWindow *drag)
{
    for (int index = 0; index < drag->messageCount; index++)
        onMessage(drag, &drag->messages[index]);

    free(drag->messages);
    drag->messages = NULL;
    drag->messageCount = 0;
}


static void onEvent(DragWindow *drag, const XEvent *event)
{
    switch (event->type) {
    case ClientMessage: onMessage(drag, &event->xclient); break;
    case SelectionNotify: onSelection(drag, &event->xselection); break;
    case SelectionRequest: onRequest(drag, &event->xselectionrequest); break;
    case PropertyNotify: onChunk(drag, &event->xproperty); break;
    }
}


static Window childAt(DragWindow *drag, Window window, int x, int y)
{
    int localX, localY;
    Window child = None;
    Window root = DefaultRootWindow(drag->display);
    XTranslateCoordinates(drag->display, root, window, x, y, &localX, &localY, &child);
    return child;
}


static Window awareWindowAt(DragWindow *drag, int x, int y)
{
    Window window = childAt(drag, DefaultRootWindow(drag->display), x, y);

    while (window && readNumber(drag, window, drag->atoms.aware) == 0)
        window = childAt(drag, window, x, y);

    return window;
}


static Window receiverOf(DragWindow *drag, Window window)
{
    Window proxy = (Window)readNumber(drag, window, drag->atoms.proxy);

    if (proxy && (Window)readNumber(drag, proxy, drag->atoms.proxy) == proxy)
        return proxy;

    return window;
}


static void retarget(DragWindow *drag, Window target)
{
    Outgoing *outgoing = &drag->outgoing;

    if (target == outgoing->target)
        return;

    sendLeave(drag);

    if (!target)
        return;

    int version = (int)readNumber(drag, target, drag->atoms.aware);
    outgoing->target = target;
    outgoing->receiver = receiverOf(drag, target);
    outgoing->version = version < dndVersion ? version : dndVersion;
    outgoing->moved = true;
    sendEnter(drag);
}


static bool escapePressed(Display *display)
{
    char keys[32];
    KeyCode escape = XKeysymToKeycode(display, XK_Escape);
    XQueryKeymap(display, keys);
    return keys[escape / 8] & (1 << (escape % 8));
}


static unsigned int trackPointer(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;
    Window root, child;
    int x, y, localX, localY;
    unsigned int buttons = 0;
    Window screen = DefaultRootWindow(drag->display);
    XQueryPointer(drag->display, screen, &root, &child, &x, &y, &localX, &localY, &buttons);
    outgoing->moved = outgoing->moved || x != outgoing->x || y != outgoing->y;
    outgoing->x = x;
    outgoing->y = y;
    return buttons;
}


static void followPointer(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;
    unsigned int buttons = trackPointer(drag);

    if (escapePressed(drag->display)) {
        sendLeave(drag);
        endOutgoing(drag);
        return;
    }

    retarget(drag, awareWindowAt(drag, outgoing->x, outgoing->y));

    if (outgoing->preview)
        XMoveWindow(drag->display, outgoing->preview, outgoing->x + previewOffset, outgoing->y + previewOffset);

    if (outgoing->target && outgoing->moved && !outgoing->waiting)
        sendPosition(drag);

    outgoing->released = (buttons & Button1Mask) == 0;
    outgoing->deadline = time(NULL) + replyTimeout;
}


static void updateOutgoing(DragWindow *drag)
{
    Outgoing *outgoing = &drag->outgoing;

    if (outgoing->active && !outgoing->released)
        followPointer(drag);

    settleRelease(drag);

    if (outgoing->active && outgoing->released && time(NULL) > outgoing->deadline) {
        sendLeave(drag);
        endOutgoing(drag);
    }
}


static void replyLate(DragWindow *drag)
{
    Incoming *incoming = &drag->incoming;

    if (incoming->replyPending && incoming->replyLate)
        sendStatus(drag);

    incoming->replyLate = incoming->replyPending;
}


static const char *previewText(const OwnedContent *content)
{
    if (content->fileCount == 0)
        return plainText(content);

    const char *name = strrchr(content->files[0], '/');
    return name ? name + 1 : content->files[0];
}


static int previewBytes(const char *text)
{
    int length = (int)strcspn(text, "\r\n");

    if (length <= previewLength)
        return length;

    length = previewLength;

    while (length > 0 && ((unsigned char)text[length] & 0xc0) == 0x80)
        length--;

    return length;
}


static Pixmap drawPreview(DragWindow *drag, XFontSet font, const char *text, int length, XRectangle size)
{
    Display *display = drag->display;
    int screen = DefaultScreen(display);
    Window root = DefaultRootWindow(display);
    Pixmap picture = XCreatePixmap(display, root, size.width, size.height, DefaultDepth(display, screen));
    GC context = XCreateGC(display, picture, 0, NULL);
    XSetForeground(display, context, WhitePixel(display, screen));
    XFillRectangle(display, picture, context, 0, 0, size.width, size.height);
    XSetForeground(display, context, BlackPixel(display, screen));
    Xutf8DrawString(display, picture, font, context, previewPadding, previewPadding - size.y, text, length);
    XFreeGC(display, context);
    return picture;
}


static Window createPreview(DragWindow *drag)
{
    char **missing = NULL;
    int missingCount = 0;
    char *fallback;
    XFontSet font = XCreateFontSet(drag->display, "fixed,*", &missing, &missingCount, &fallback);
    XFreeStringList(missing);

    if (!font)
        return None;

    const char *text = previewText(&drag->outgoing.content);
    int length = previewBytes(text);
    XRectangle size;
    Xutf8TextExtents(font, text, length, NULL, &size);
    size.width += previewPadding * 2;
    size.height += previewPadding * 2;
    Pixmap picture = drawPreview(drag, font, text, length, size);
    XSetWindowAttributes attributes = { .override_redirect = True, .background_pixmap = picture };
    Window root = DefaultRootWindow(drag->display);
    int x = drag->outgoing.x + previewOffset;
    int y = drag->outgoing.y + previewOffset;
    Window preview = XCreateWindow(
        drag->display, root, x, y, size.width, size.height, 0, CopyFromParent, InputOutput, CopyFromParent,
        CWOverrideRedirect | CWBackPixmap, &attributes
    );
    XMapRaised(drag->display, preview);
    XFreePixmap(drag->display, picture);
    XFreeFontSet(drag->display, font);
    return preview;
}


static void announce(DragWindow *drag)
{
    const long version = dndVersion;
    const unsigned char *bytes = (const unsigned char *)&version;
    XChangeProperty(drag->display, drag->window, drag->atoms.aware, XA_ATOM, 32, PropModeReplace, bytes, 1);
}


void impressiveDragAttach(void *display, void *window, ImpressiveDragListener listener)
{
    Display *connection = findWindow(window) ? NULL : XOpenDisplay(DisplayString((Display *)display));

    if (!connection)
        return;

    DragWindow *drag = calloc(1, sizeof(DragWindow));
    drag->next = dragWindows;
    drag->handle = window;
    drag->window = (Window)(uintptr_t)window;
    drag->display = connection;
    drag->atoms = loadAtoms(connection);
    drag->listener = listener;
    XSync((Display *)display, False);
    drag->messenger = XCreateSimpleWindow(connection, drag->window, -10, -10, 1, 1, 0, 0, 0);

    if (!dragWindows)
        previousErrorHandler = XSetErrorHandler(onError);

    interceptMessages(drag, display);
    dragWindows = drag;
    XSelectInput(connection, drag->messenger, PropertyChangeMask);
    announce(drag);
    XFlush(connection);
}


void impressiveDragPoll(void *window)
{
    DragWindow *drag = findWindow(window);

    if (!drag)
        return;

    replyLate(drag);
    onToolkitMessages(drag);

    while (XPending(drag->display)) {
        XEvent event;
        XNextEvent(drag->display, &event);
        onEvent(drag, &event);
    }

    updateOutgoing(drag);
    XFlush(drag->display);
}


void impressiveDragAnswer(void *window, bool accepted)
{
    DragWindow *drag = findWindow(window);

    if (!drag || !drag->incoming.source)
        return;

    drag->incoming.accepted = accepted;

    if (drag->incoming.replyPending)
        sendStatus(drag);

    XFlush(drag->display);
}


bool impressiveDragStart(void *window, ImpressiveDragContent content)
{
    DragWindow *drag = findWindow(window);

    if (!drag || drag->outgoing.active || (trackPointer(drag) & Button1Mask) == 0)
        return false;

    Atom types[4];
    drag->outgoing.active = true;
    drag->outgoing.content = copyContent(content);
    int count = offeredTypes(drag, types);
    const unsigned char *bytes = (const unsigned char *)types;
    XChangeProperty(drag->display, drag->messenger, drag->atoms.typeList, XA_ATOM, 32, PropModeReplace, bytes, count);
    XSetSelectionOwner(drag->display, drag->atoms.selection, drag->messenger, CurrentTime);
    drag->outgoing.preview = createPreview(drag);
    XFlush(drag->display);
    return true;
}
