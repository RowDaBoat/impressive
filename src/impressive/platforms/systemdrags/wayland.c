#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <signal.h>
#include <unistd.h>
#include <wayland-client.h>
#include "urilist.h"

enum {
    seatVersion = 1,
    managerVersion = 3,
    readSize = 4096
};

typedef enum {
    uriListType,
    textType,
    typeCount
} ContentType;

typedef struct {
    struct wl_data_offer *offer;
    bool offered[typeCount];
    uint32_t action;
} Offer;

typedef struct {
    int file;
    char *data;
    size_t length;
} Reader;

typedef struct Writer {
    struct Writer *next;
    int file;
    char *data;
    size_t length;
    size_t written;
} Writer;

typedef struct {
    Offer *offer;
    struct wl_surface *surface;
    uint32_t serial;
    bool loaded;
    bool told;
    bool accepted;
    bool dropPending;
    double x, y;
    Reader readers[typeCount];
    OwnedContent content;
} Incoming;

typedef struct {
    struct wl_data_source *source;
    struct wl_surface *surface;
    OwnedContent content;
} Outgoing;

typedef struct DragWindow {
    struct DragWindow *next;
    struct wl_surface *surface;
    ImpressiveDragListener listener;
} DragWindow;

static const char *const mimeTypes[typeCount] = { "text/uri-list", "text/plain;charset=utf-8" };
static DragWindow *dragWindows;
static struct wl_display *connection;
static struct wl_event_queue *queue;
static struct wl_event_queue *parkedQueue;
static struct wl_seat *seat;
static struct wl_pointer *pointer;
static struct wl_data_device_manager *manager;
static struct wl_data_device *device;
static uint32_t pressSerial;
static bool pressed;
static Offer *latestOffer;
static Incoming incoming;
static Outgoing outgoing;
static Writer *writers;


static DragWindow *findWindow(void *surface)
{
    DragWindow *drag = dragWindows;

    while (drag && drag->surface != surface)
        drag = drag->next;

    return drag;
}


static void tell(struct wl_surface *surface, int phase)
{
    DragWindow *drag = findWindow(surface);

    if (drag)
        drag->listener(surface, phase, incoming.x, incoming.y, sharedContent(&incoming.content));
}


static void onOfferType(void *data, struct wl_data_offer *handle, const char *type)
{
    Offer *offer = data;

    for (int index = 0; index < typeCount; index++) {
        if (strcmp(type, mimeTypes[index]) == 0)
            offer->offered[index] = true;
    }
}


static void onOfferActions(void *data, struct wl_data_offer *handle, uint32_t actions)
{
}


static void onOfferAction(void *data, struct wl_data_offer *handle, uint32_t action)
{
    Offer *offer = data;
    offer->action = action;
}


static const struct wl_data_offer_listener offerListener = {
    .offer = onOfferType,
    .source_actions = onOfferActions,
    .action = onOfferAction
};


static void destroyOffer(Offer *offer)
{
    if (!offer)
        return;

    if (offer == latestOffer)
        latestOffer = NULL;

    wl_data_offer_destroy(offer->offer);
    free(offer);
}


static void resetIncoming(void)
{
    for (int index = 0; index < typeCount; index++) {
        if (incoming.readers[index].file >= 0)
            close(incoming.readers[index].file);

        free(incoming.readers[index].data);
    }

    destroyOffer(incoming.offer);
    clearContent(&incoming.content);
    incoming = (Incoming) { 0 };
    incoming.readers[uriListType].file = -1;
    incoming.readers[textType].file = -1;
}


static void onDataOffer(void *data, struct wl_data_device *handle, struct wl_data_offer *id)
{
    destroyOffer(latestOffer);
    latestOffer = calloc(1, sizeof(Offer));
    latestOffer->offer = id;
    wl_data_offer_add_listener(id, &offerListener, latestOffer);
}


static void replyToOffer(void)
{
    Offer *offer = incoming.offer;
    const char *type = offer->offered[uriListType] ? mimeTypes[uriListType] : mimeTypes[textType];
    bool accepted = incoming.accepted && (offer->offered[uriListType] || offer->offered[textType]);
    uint32_t action = accepted ? WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY : WL_DATA_DEVICE_MANAGER_DND_ACTION_NONE;
    wl_data_offer_accept(offer->offer, incoming.serial, accepted ? type : NULL);

    if (wl_data_offer_get_version(offer->offer) >= WL_DATA_OFFER_SET_ACTIONS_SINCE_VERSION)
        wl_data_offer_set_actions(offer->offer, action, action);
}


static void startReading(ContentType type)
{
    int files[2];

    if (!incoming.offer->offered[type] || pipe2(files, O_CLOEXEC | O_NONBLOCK) != 0)
        return;

    fcntl(files[1], F_SETFL, 0);
    wl_data_offer_receive(incoming.offer->offer, mimeTypes[type], files[1]);
    close(files[1]);
    incoming.readers[type].file = files[0];
}


static void onEnter(
    void *data, struct wl_data_device *handle, uint32_t serial, struct wl_surface *surface,
    wl_fixed_t x, wl_fixed_t y, struct wl_data_offer *id
)
{
    resetIncoming();

    if (!id || !latestOffer || latestOffer->offer != id)
        return;

    if (!findWindow(surface)) {
        destroyOffer(latestOffer);
        return;
    }

    incoming.offer = latestOffer;
    latestOffer = NULL;
    incoming.surface = surface;
    incoming.serial = serial;
    incoming.accepted = true;
    incoming.x = wl_fixed_to_double(x);
    incoming.y = wl_fixed_to_double(y);
    replyToOffer();
    startReading(uriListType);
    startReading(textType);
}


static void tellMove(void)
{
    if (!incoming.loaded || !hasContent(&incoming.content))
        return;

    incoming.told = true;
    tell(incoming.surface, dragMovePhase);
}


static void onMotion(void *data, struct wl_data_device *handle, uint32_t time, wl_fixed_t x, wl_fixed_t y)
{
    incoming.x = wl_fixed_to_double(x);
    incoming.y = wl_fixed_to_double(y);
    tellMove();
}


static void onLeave(void *data, struct wl_data_device *handle)
{
    if (incoming.dropPending)
        return;

    if (incoming.told)
        tell(incoming.surface, dragLeavePhase);

    resetIncoming();
}


static void finishDrop(void)
{
    Offer *offer = incoming.offer;
    bool finishable = wl_data_offer_get_version(offer->offer) >= WL_DATA_OFFER_FINISH_SINCE_VERSION;

    if (hasContent(&incoming.content))
        tell(incoming.surface, dragReleasePhase);

    if (finishable && incoming.accepted && offer->action != WL_DATA_DEVICE_MANAGER_DND_ACTION_NONE)
        wl_data_offer_finish(offer->offer);

    resetIncoming();
}


static void onDrop(void *data, struct wl_data_device *handle)
{
    if (!incoming.offer)
        return;

    if (incoming.loaded)
        finishDrop();
    else
        incoming.dropPending = true;
}


static void onSelection(void *data, struct wl_data_device *handle, struct wl_data_offer *id)
{
    if (id && latestOffer && latestOffer->offer == id)
        destroyOffer(latestOffer);
}


static const struct wl_data_device_listener deviceListener = {
    .data_offer = onDataOffer,
    .enter = onEnter,
    .leave = onLeave,
    .motion = onMotion,
    .drop = onDrop,
    .selection = onSelection
};


static void store(ContentType type)
{
    Reader *reader = &incoming.readers[type];
    char *text = strndup(reader->data ? reader->data : "", reader->length);
    close(reader->file);
    reader->file = -1;

    if (type == textType) {
        incoming.content.text = text;
        return;
    }

    readUriList(&incoming.content, text);
    free(text);
}


static void readContent(ContentType type)
{
    Reader *reader = &incoming.readers[type];
    ssize_t count = reader->file < 0 ? -1 : 1;

    while (count > 0) {
        reader->data = realloc(reader->data, reader->length + readSize);
        count = read(reader->file, reader->data + reader->length, readSize);
        reader->length += count > 0 ? count : 0;
    }

    bool waiting = count < 0 && (errno == EAGAIN || errno == EINTR);

    if (reader->file >= 0 && !waiting)
        store(type);
}


static void updateIncoming(void)
{
    if (!incoming.offer || incoming.loaded)
        return;

    readContent(uriListType);
    readContent(textType);

    if (incoming.readers[uriListType].file >= 0 || incoming.readers[textType].file >= 0)
        return;

    incoming.loaded = true;

    if (incoming.dropPending)
        finishDrop();
    else
        tellMove();
}


static bool writePart(Writer *writer)
{
    ssize_t count = write(writer->file, writer->data + writer->written, writer->length - writer->written);

    if (count < 0)
        return errno == EAGAIN || errno == EINTR;

    writer->written += count;
    return writer->written < writer->length;
}


static void updateWriters(void)
{
    if (!writers)
        return;

    void (*previous)(int) = signal(SIGPIPE, SIG_IGN);
    Writer **link = &writers;

    while (*link) {
        Writer *writer = *link;

        if (writePart(writer)) {
            link = &writer->next;
        } else {
            *link = writer->next;
            close(writer->file);
            free(writer->data);
            free(writer);
        }
    }

    signal(SIGPIPE, previous);
}


static void onSourceTarget(void *data, struct wl_data_source *source, const char *type)
{
}


static void onSourceSend(void *data, struct wl_data_source *source, const char *type, int file)
{
    bool uris = strcmp(type, mimeTypes[uriListType]) == 0;
    Writer *writer = calloc(1, sizeof(Writer));
    writer->next = writers;
    writer->file = file;
    writer->data = uris ? writeUriList(&outgoing.content) : copyText(plainText(&outgoing.content));
    writer->length = strlen(writer->data);
    fcntl(file, F_SETFL, O_NONBLOCK);
    writers = writer;
}


static void tellEnd(void)
{
    if (pressed)
        tell(outgoing.surface, dragEndPhase);

    pressed = false;
}


static void endOutgoing(void *data, struct wl_data_source *source)
{
    tellEnd();
    wl_data_source_destroy(source);
    clearContent(&outgoing.content);
    outgoing = (Outgoing) { 0 };
}


static void onSourceDropped(void *data, struct wl_data_source *source)
{
    tellEnd();
}


static void onSourceAction(void *data, struct wl_data_source *source, uint32_t action)
{
}


static const struct wl_data_source_listener sourceListener = {
    .target = onSourceTarget,
    .send = onSourceSend,
    .cancelled = endOutgoing,
    .dnd_drop_performed = onSourceDropped,
    .dnd_finished = endOutgoing,
    .action = onSourceAction
};


static void onPointerEnter(
    void *data, struct wl_pointer *handle, uint32_t serial, struct wl_surface *surface, wl_fixed_t x, wl_fixed_t y
)
{
}


static void onPointerLeave(void *data, struct wl_pointer *handle, uint32_t serial, struct wl_surface *surface)
{
}


static void onPointerMotion(void *data, struct wl_pointer *handle, uint32_t time, wl_fixed_t x, wl_fixed_t y)
{
}


static void onPointerButton(
    void *data, struct wl_pointer *handle, uint32_t serial, uint32_t time, uint32_t button, uint32_t state
)
{
    if (button != BTN_LEFT)
        return;

    pressed = state == WL_POINTER_BUTTON_STATE_PRESSED;

    if (pressed)
        pressSerial = serial;
}


static void onPointerAxis(void *data, struct wl_pointer *handle, uint32_t time, uint32_t axis, wl_fixed_t value)
{
}


static const struct wl_pointer_listener pointerListener = {
    .enter = onPointerEnter,
    .leave = onPointerLeave,
    .motion = onPointerMotion,
    .button = onPointerButton,
    .axis = onPointerAxis
};


static void onCapabilities(void *data, struct wl_seat *handle, uint32_t capabilities)
{
    bool hasPointer = capabilities & WL_SEAT_CAPABILITY_POINTER;

    if (hasPointer && !pointer) {
        pointer = wl_seat_get_pointer(handle);
        wl_pointer_add_listener(pointer, &pointerListener, NULL);
    }

    if (!hasPointer && pointer) {
        wl_pointer_destroy(pointer);
        pointer = NULL;
    }
}


static void onSeatName(void *data, struct wl_seat *handle, const char *name)
{
}


static const struct wl_seat_listener seatListener = {
    .capabilities = onCapabilities,
    .name = onSeatName
};


static uint32_t lower(uint32_t left, uint32_t right)
{
    return left < right ? left : right;
}


static void onGlobal(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    if (!seat && strcmp(interface, wl_seat_interface.name) == 0) {
        seat = wl_registry_bind(registry, name, &wl_seat_interface, lower(version, seatVersion));
        wl_seat_add_listener(seat, &seatListener, NULL);
    }

    if (!manager && strcmp(interface, wl_data_device_manager_interface.name) == 0) {
        uint32_t bound = lower(version, managerVersion);
        manager = wl_registry_bind(registry, name, &wl_data_device_manager_interface, bound);
    }
}


static void onGlobalRemoved(void *data, struct wl_registry *registry, uint32_t name)
{
}


static const struct wl_registry_listener registryListener = {
    .global = onGlobal,
    .global_remove = onGlobalRemoved
};


static void connect(struct wl_display *display)
{
    connection = display;
    queue = wl_display_create_queue(display);
    struct wl_display *wrapper = wl_proxy_create_wrapper(display);
    wl_proxy_set_queue((struct wl_proxy *)wrapper, queue);
    struct wl_registry *registry = wl_display_get_registry(wrapper);
    wl_proxy_wrapper_destroy(wrapper);
    wl_registry_add_listener(registry, &registryListener, NULL);
    wl_display_roundtrip_queue(display, queue);
    resetIncoming();

    if (!seat || !manager)
        return;

    device = wl_data_device_manager_get_data_device(manager, seat);
    wl_data_device_add_listener(device, &deviceListener, NULL);
    wl_display_roundtrip_queue(display, queue);
}


void impressiveDragAttach(void *display, void *window, ImpressiveDragListener listener)
{
    if (findWindow(window))
        return;

    if (!connection)
        connect(display);

    DragWindow *drag = calloc(1, sizeof(DragWindow));
    drag->next = dragWindows;
    drag->surface = window;
    drag->listener = listener;
    dragWindows = drag;
}


void impressiveDragPark(void *dataDevice)
{
    if (!dataDevice || parkedQueue)
        return;

    parkedQueue = wl_display_create_queue(connection);
    wl_proxy_set_queue(dataDevice, parkedQueue);
}


static void updateParked(void)
{
    if (parkedQueue && !incoming.offer && !outgoing.source)
        wl_display_dispatch_queue_pending(connection, parkedQueue);
}


void impressiveDragPoll(void *window)
{
    wl_display_dispatch_queue_pending(connection, queue);
    updateIncoming();
    updateWriters();
    updateParked();
    wl_display_flush(connection);
}


void impressiveDragAnswer(void *window, bool accepted)
{
    if (!incoming.offer || incoming.dropPending || incoming.surface != window || incoming.accepted == accepted)
        return;

    incoming.accepted = accepted;
    replyToOffer();
    wl_display_flush(connection);
}


static void offerTypes(struct wl_data_source *source)
{
    if (offersUris(&outgoing.content))
        wl_data_source_offer(source, mimeTypes[uriListType]);

    if (offersText(&outgoing.content))
        wl_data_source_offer(source, mimeTypes[textType]);
}


bool impressiveDragStart(void *window, ImpressiveDragContent content)
{
    if (!device || !pressed || outgoing.source)
        return false;

    struct wl_data_source *source = wl_data_device_manager_create_data_source(manager);
    outgoing = (Outgoing) { .source = source, .surface = window, .content = copyContent(content) };
    wl_data_source_add_listener(source, &sourceListener, NULL);
    offerTypes(source);

    if (wl_data_source_get_version(source) >= WL_DATA_SOURCE_SET_ACTIONS_SINCE_VERSION)
        wl_data_source_set_actions(source, WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY);

    wl_data_device_start_drag(device, source, window, NULL, pressSerial);
    wl_display_flush(connection);
    return true;
}
