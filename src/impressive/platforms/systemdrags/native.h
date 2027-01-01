#pragma once

#include <stdbool.h>

enum {
    dragMovePhase,
    dragLeavePhase,
    dragReleasePhase,
    dragEndPhase
};

typedef struct {
    const char **files;
    int fileCount;
    const char *url;
    const char *text;
} ImpressiveDragContent;

typedef void (*ImpressiveDragListener)(void *window, int phase, double x, double y, ImpressiveDragContent content);

void impressiveDragAttach(void *display, void *window, ImpressiveDragListener listener);
void impressiveDragPoll(void *window);
void impressiveDragAnswer(void *window, bool accepted);
bool impressiveDragStart(void *window, ImpressiveDragContent content);
void impressiveDragPark(void *dataDevice);
