#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include "native.h"

static const CGFloat textPreviewSize = 13;
static const CGFloat filePreviewSize = 32;
static const CGFloat fileStackOffset = 4;
static const NSUInteger textPreviewLength = 60;
static char dragViewKey;


@interface ImpressiveDragView : NSView <NSDraggingSource>
@property(nonatomic) ImpressiveDragListener listener;
@property(nonatomic) BOOL accepted;
@property(nonatomic) BOOL hovered;
@property(nonatomic, copy) NSArray<NSString *> *files;
@property(nonatomic, copy) NSString *url;
@property(nonatomic, copy) NSString *text;
@end


@implementation ImpressiveDragView

- (BOOL)isFlipped
{
    return YES;
}


- (NSView *)hitTest:(NSPoint)point
{
    return nil;
}


- (void)readContent:(NSPasteboard *)pasteboard
{
    NSArray<NSURL *> *urls = [pasteboard readObjectsForClasses:@[[NSURL class]] options:nil];
    NSMutableArray<NSString *> *files = [NSMutableArray array];
    NSString *link = @"";

    for (NSURL *url in urls) {
        if (url.isFileURL)
            [files addObject:url.path];
        else if (link.length == 0)
            link = url.absoluteString;
    }

    NSString *text = [pasteboard stringForType:NSPasteboardTypeString];
    self.files = files;
    self.url = files.count > 0 ? @"" : link;
    self.text = files.count > 0 || text == nil ? @"" : text;
}


- (BOOL)hasContent
{
    return self.files.count > 0 || self.url.length > 0 || self.text.length > 0;
}


- (void)tell:(int)phase at:(NSPoint)location
{
    NSPoint point = [self convertPoint:location fromView:nil];
    int count = (int)self.files.count;
    const char **paths = calloc(count + 1, sizeof(char *));

    for (int index = 0; index < count; index++)
        paths[index] = self.files[index].fileSystemRepresentation;

    ImpressiveDragContent content = { paths, count, self.url.UTF8String, self.text.UTF8String };
    self.listener((__bridge void *)self.window, phase, point.x, point.y, content);
    free(paths);
}


- (NSDragOperation)operation
{
    return self.hovered && self.accepted ? NSDragOperationCopy : NSDragOperationNone;
}


- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
    [self readContent:sender.draggingPasteboard];
    self.accepted = YES;
    self.hovered = [self hasContent];
    return [self draggingUpdated:sender];
}


- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender
{
    if (self.hovered)
        [self tell:dragMovePhase at:sender.draggingLocation];

    return [self operation];
}


- (void)leave
{
    if (self.hovered)
        [self tell:dragLeavePhase at:NSZeroPoint];

    self.hovered = NO;
}


- (void)draggingExited:(id<NSDraggingInfo>)sender
{
    [self leave];
}


- (void)draggingEnded:(id<NSDraggingInfo>)sender
{
    [self leave];
}


- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
    if (!self.hovered)
        return NO;

    [self tell:dragReleasePhase at:sender.draggingLocation];
    self.hovered = NO;
    return YES;
}


- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context
{
    return NSDragOperationCopy;
}


- (void)draggingSession:(NSDraggingSession *)session
           endedAtPoint:(NSPoint)point
              operation:(NSDragOperation)operation
{
    NSEvent *release = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp
                                          location:[self.window convertPointFromScreen:point]
                                     modifierFlags:0
                                         timestamp:NSProcessInfo.processInfo.systemUptime
                                      windowNumber:self.window.windowNumber
                                           context:nil
                                       eventNumber:0
                                        clickCount:1
                                          pressure:0];
    [NSApp postEvent:release atStart:NO];
}

@end


static ImpressiveDragView *dragView(void *window)
{
    return objc_getAssociatedObject((__bridge NSWindow *)window, &dragViewKey);
}


void impressiveDragAttach(void *display, void *handle, ImpressiveDragListener listener)
{
    if (dragView(handle))
        return;

    NSWindow *window = (__bridge NSWindow *)handle;
    NSView *content = window.contentView;
    ImpressiveDragView *view = [[ImpressiveDragView alloc] initWithFrame:content.bounds];
    view.listener = listener;
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [view registerForDraggedTypes:@[NSPasteboardTypeFileURL, NSPasteboardTypeURL, NSPasteboardTypeString]];
    [content addSubview:view];
    objc_setAssociatedObject(window, &dragViewKey, view, OBJC_ASSOCIATION_RETAIN);
}


void impressiveDragPoll(void *window)
{
}


void impressiveDragAnswer(void *window, bool accepted)
{
    dragView(window).accepted = accepted;
}


static NSDraggingItem *fileItem(NSString *path, NSPoint point, NSUInteger index)
{
    NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:path];
    CGFloat offset = index * fileStackOffset;
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:[NSURL fileURLWithPath:path]];
    [item setDraggingFrame:NSMakeRect(point.x + offset, point.y + offset, filePreviewSize, filePreviewSize)
                  contents:icon];
    return item;
}


static NSString *shortened(NSString *text)
{
    if (text.length <= textPreviewLength)
        return text;

    NSRange range = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, textPreviewLength)];
    return [[text substringWithRange:range] stringByAppendingString:@"…"];
}


static NSImage *textPreview(NSString *text)
{
    NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont systemFontOfSize:textPreviewSize],
        NSForegroundColorAttributeName: NSColor.labelColor
    };
    NSString *shown = shortened(text);
    NSSize size = [shown sizeWithAttributes:attributes];
    return [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect bounds) {
        [shown drawInRect:bounds withAttributes:attributes];
        return YES;
    }];
}


static NSDraggingItem *textItem(NSString *url, NSString *text, NSPoint point)
{
    NSPasteboardItem *content = [[NSPasteboardItem alloc] init];
    NSString *shown = text.length > 0 ? text : url;
    [content setString:shown forType:NSPasteboardTypeString];

    if (url.length > 0)
        [content setString:url forType:NSPasteboardTypeURL];

    NSImage *image = textPreview(shown);
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:content];
    [item setDraggingFrame:NSMakeRect(point.x, point.y, image.size.width, image.size.height) contents:image];
    return item;
}


static NSArray<NSDraggingItem *> *draggingItems(ImpressiveDragContent content, NSPoint point)
{
    NSMutableArray<NSDraggingItem *> *items = [NSMutableArray array];

    for (int index = 0; index < content.fileCount; index++)
        [items addObject:fileItem(@(content.files[index]), point, index)];

    if (items.count == 0)
        [items addObject:textItem(@(content.url), @(content.text), point)];

    return items;
}


bool impressiveDragStart(void *handle, ImpressiveDragContent content)
{
    ImpressiveDragView *view = dragView(handle);
    NSWindow *window = view.window;

    if (window == nil || (NSEvent.pressedMouseButtons & 1) == 0)
        return false;

    NSPoint location = window.mouseLocationOutsideOfEventStream;
    NSEvent *drag = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged
                                       location:location
                                  modifierFlags:0
                                      timestamp:NSProcessInfo.processInfo.systemUptime
                                   windowNumber:window.windowNumber
                                        context:nil
                                    eventNumber:0
                                     clickCount:1
                                       pressure:1];
    NSPoint point = [view convertPoint:location fromView:nil];
    return [view beginDraggingSessionWithItems:draggingItems(content, point) event:drag source:view] != nil;
}
