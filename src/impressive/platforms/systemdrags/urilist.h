#pragma once

#include <ctype.h>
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
