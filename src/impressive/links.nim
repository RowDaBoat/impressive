{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/strutils

const
  schemes = ["https://", "http://"]
  trailing = {'.', ',', ';', ':', '!', '?', '\'', '"'}
  closers = [(')', '('), (']', '['), ('}', '{')]


proc schemeAt(text: string; index: int): int =
  for scheme in schemes:
    if text.continuesWith(scheme, index):
      return scheme.len


proc startsWord(text: string; index: int): bool =
  index == 0 or not text[index - 1].isAlphaNumeric


proc runEnd(text: string; start: int): int =
  result = start

  while result < text.len and text[result] notin Whitespace:
    inc result


proc matched(text: string; first, last: int; closer, opener: char): bool =
  let inner = text[first ..< last]
  inner.count(opener) > inner.count(closer)


proc closesOutside(text: string; first, last: int): bool =
  let ending = text[last - 1]

  for (closer, opener) in closers:
    if ending == closer and not text.matched(first, last - 1, closer, opener):
      return true


proc trimmedEnd(text: string; first, last: int): int =
  result = last

  while result > first and (text[result - 1] in trailing or text.closesOutside(first, result)):
    dec result


proc linkAt(text: string; index: int): Slice[int] =
  let scheme = text.schemeAt(index)

  if scheme == 0 or not text.startsWord(index):
    return 0 .. -1

  let last = text.trimmedEnd(index, text.runEnd(index))

  if last <= index + scheme:
    return 0 .. -1

  index ..< last


proc wholeLink*(text: string): string =
  let content = text.strip

  if content.linkAt(0) == 0 .. content.high:
    return content


proc findLinks*(text: string): seq[Slice[int]] =
  var index = text.find("http")

  while index >= 0:
    let link = text.linkAt(index)
    let next = if link.len > 0: link.b + 1 else: index + 1

    if link.len > 0:
      result.add link

    index = text.find("http", next)


{.pop.}
