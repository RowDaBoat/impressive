#pragma once

#include <ctype.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "native.h"

typedef struct {
    char **files;
    int fileCount;
    char *url;
    char *text;
} OwnedContent;


static char *copyText(const char *text)
{
    return strdup(text ? text : "");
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


static int hexValue(char digit)
{
    return isdigit((unsigned char)digit) ? digit - '0' : tolower((unsigned char)digit) - 'a' + 10;
}


static bool isEscape(const char *text)
{
    return text[0] == '%' && isxdigit((unsigned char)text[1]) && isxdigit((unsigned char)text[2]);
}


static char *decodeUri(const char *uri)
{
    char *decoded = malloc(strlen(uri) + 1);
    char *end = decoded;

    while (*uri) {
        bool escaped = isEscape(uri);
        *end++ = escaped ? (char)(hexValue(uri[1]) * 16 + hexValue(uri[2])) : *uri;
        uri += escaped ? 3 : 1;
    }

    *end = 0;
    return decoded;
}


static void addFile(OwnedContent *content, const char *uri)
{
    const char *path = strchr(uri + strlen("file://"), '/');

    if (!path)
        return;

    content->files = realloc(content->files, (content->fileCount + 1) * sizeof(char *));
    content->files[content->fileCount++] = decodeUri(path);
}


static void addUri(OwnedContent *content, const char *uri)
{
    if (uri[0] == '#')
        return;

    if (strncmp(uri, "file://", strlen("file://")) == 0)
        addFile(content, uri);
    else if (!content->url)
        content->url = copyText(uri);
}


static void readUriList(OwnedContent *content, char *list)
{
    char *rest = NULL;

    for (char *line = strtok_r(list, "\r\n", &rest); line; line = strtok_r(NULL, "\r\n", &rest))
        addUri(content, line);
}


static uint32_t wideUnit(const char *data, size_t index)
{
    uint16_t unit;
    memcpy(&unit, data + index * sizeof(unit), sizeof(unit));
    return unit;
}


static bool isSurrogatePair(uint32_t high, uint32_t low)
{
    return (high & 0xfc00) == 0xd800 && (low & 0xfc00) == 0xdc00;
}


static char *appendCharacter(char *end, uint32_t character)
{
    const unsigned char leads[] = { 0, 0xc0, 0xe0, 0xf0 };
    int tails = (character >= 0x80) + (character >= 0x800) + (character >= 0x10000);
    *end++ = (char)(leads[tails] | character >> (tails * 6));

    while (tails-- > 0)
        *end++ = (char)(0x80 | (character >> (tails * 6) & 0x3f));

    return end;
}


static bool isLineEnd(uint32_t unit)
{
    return unit == 0 || unit == '\r' || unit == '\n';
}


static char *readWideLine(const char *data, size_t length)
{
    size_t count = length / sizeof(uint16_t);
    char *line = malloc(count * 3 + 1);
    char *end = line;

    for (size_t index = 0; index < count && !isLineEnd(wideUnit(data, index)); index++) {
        uint32_t character = wideUnit(data, index);
        uint32_t next = index + 1 < count ? wideUnit(data, index + 1) : 0;

        if (isSurrogatePair(character, next)) {
            character = 0x10000 + ((character & 0x3ff) << 10) + (next & 0x3ff);
            index++;
        }

        end = appendCharacter(end, character);
    }

    *end = 0;
    return line;
}


static char *readLine(const char *data, size_t length)
{
    size_t end = 0;

    while (end < length && !isLineEnd((unsigned char)data[end]))
        end++;

    return strndup(data ? data : "", end);
}


static void readMozUrl(OwnedContent *content, const char *data, size_t length)
{
    bool wide = length > 1 && (data[0] == 0 || data[1] == 0);
    char *uri = wide ? readWideLine(data, length) : readLine(data, length);

    if (uri[0])
        addUri(content, uri);

    free(uri);
}


static char *appendUri(char *end, const char *path)
{
    end += sprintf(end, "file://");

    for (; *path; path++) {
        bool plain = isalnum((unsigned char)*path) || strchr("/-_.~", *path);
        end += sprintf(end, plain ? "%c" : "%%%02X", (unsigned char)*path);
    }

    return end + sprintf(end, "\r\n");
}


static char *writeUriList(const OwnedContent *content)
{
    size_t length = strlen(content->url) + 3;

    for (int index = 0; index < content->fileCount; index++)
        length += strlen(content->files[index]) * 3 + strlen("file://\r\n");

    char *list = malloc(length + 1);
    char *end = list;
    *end = 0;

    for (int index = 0; index < content->fileCount; index++)
        end = appendUri(end, content->files[index]);

    if (content->fileCount == 0 && content->url[0])
        sprintf(end, "%s\r\n", content->url);

    return list;
}


static const char *plainText(const OwnedContent *content)
{
    return content->text[0] ? content->text : content->url;
}


static bool offersUris(const OwnedContent *content)
{
    return content->fileCount > 0 || content->url[0];
}


static bool offersText(const OwnedContent *content)
{
    return content->fileCount == 0 && plainText(content)[0];
}
