import links

type
  Files* = object
    paths*: seq[string]

  Url* = object
    address*: string

  Text* = object
    content*: string

  DragContent* = object
    files*: seq[string]
    url*: string
    text*: string


proc isEmpty*(content: DragContent): bool =
  content.files.len == 0 and content.url.len == 0 and content.text.len == 0


proc withLink*(content: DragContent): DragContent =
  result = content

  if content.url.len == 0:
    result.url = content.text.wholeLink


proc toContent*[T](payload: T): DragContent =
  when T is Files:
    DragContent(files: payload.paths)
  elif T is Url:
    DragContent(url: payload.address)
  elif T is Text:
    DragContent(text: payload.content).withLink
  else:
    DragContent()


proc offers*[T](content: DragContent; kind: typedesc[T]): bool =
  when T is Files:
    content.files.len > 0
  elif T is Url:
    content.url.len > 0
  elif T is Text:
    content.text.len > 0
  else:
    false


proc fromContent*[T](content: DragContent; kind: typedesc[T]): T =
  when T is Files:
    Files(paths: content.files)
  elif T is Url:
    Url(address: content.url)
  elif T is Text:
    Text(content: content.text)
