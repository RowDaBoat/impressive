import std/algorithm
import std/hashes
import std/tables
import std/unicode
import vmath
import truetype
import image

const
  atlasSize* = 1024
  glyphPadding = 1
  bakedRunes = 32 .. 126
  ellipsisRune = 0x2026
  widthTolerance = 0.01'f32

type
  FontId* = distinct Hash

  Font* = object
    id*: FontId
    data*: string
    sizes*: seq[float32]

  Glyph* = object
    uv0*, uv1*: Vec2
    size*: Vec2
    offset*: Vec2
    advance*: float32
    exact*: bool

  BakedGlyph = object
    uv0, uv1: Vec2
    size: Vec2
    offset: Vec2

  GlyphKey = tuple[codepoint: int32, sizeIndex: int]

  LoadedFont = ref object
    data: string
    info: Fontinfo
    sizes: seq[float32]
    glyphs: Table[GlyphKey, BakedGlyph]

  Atlas* = ref object
    size*: int
    pixels*: seq[uint8]
    dirty*: bool
    whiteUv*: Vec2
    scale: float32
    cursor: IVec2
    rowHeight: int32
    fonts: seq[LoadedFont]
    indices: Table[FontId, int]
    images*: seq[Image]
    imagesDirty*: bool
    imageIndices: Table[ImageId, int]

  LineMetrics* = object
    ascent*, descent*, lineGap*: float32

  RuneKind* = enum
    letter, space, newline

  TextShape* = object
    offsets*: seq[int]
    positions*: seq[float32]
    kinds*: seq[RuneKind]
    height*: float32
    lineAdvance*: float32
    ellipsis*: string
    ellipsisWidth*: float32

  TextLine* = object
    first*, last*: int
    width*: float32
    ellipsis*: bool

proc `==`*(a, b: FontId): bool {.borrow.}
proc hash*(id: FontId): Hash {.borrow.}

proc reset(atlas: Atlas) =
  atlas.pixels = newSeq[uint8](atlas.size * atlas.size)
  for y in 0 ..< 2:
    for x in 0 ..< 2:
      atlas.pixels[y * atlas.size + x] = 255
  atlas.whiteUv = vec2(1, 1) / atlas.size.float32
  atlas.cursor = ivec2(2 + glyphPadding, 0)
  atlas.rowHeight = 2
  atlas.dirty = true
  for font in atlas.fonts:
    font.glyphs.clear()

proc toSize*(size: SomeNumber): float32 =
  size.float32

proc font*(data: string; sizes: varargs[float32, toSize]): Font =
  result = Font(id: FontId(hash(data)), data: data, sizes: if sizes.len > 0: @sizes else: @[16'f32])
  result.sizes.sort()

proc load(font: Font): LoadedFont =
  result = LoadedFont(data: font.data, sizes: font.sizes)
  let bytes = cast[ptr uint8](result.data.cstring)
  if initFont(addr result.info, bytes, getFontOffsetForIndex(bytes, 0)) == 0:
    raise newException(ValueError, "Invalid font data")

proc newAtlas*(fonts: openArray[Font]; images: openArray[Image] = []; size = atlasSize): Atlas =
  result = Atlas(size: size, imagesDirty: images.len > 0)
  for image in images:
    if image.id notin result.imageIndices:
      result.imageIndices[image.id] = result.images.len
      result.images.add image
  for font in fonts:
    if font.id notin result.indices:
      result.indices[font.id] = result.fonts.len
      result.fonts.add font.load()
  result.reset()

proc imageIndex*(atlas: Atlas; id: ImageId): int =
  atlas.imageIndices.getOrDefault(id, -1)

proc hasFonts*(atlas: Atlas): bool =
  atlas.fonts.len > 0

proc font(atlas: Atlas; id: FontId): LoadedFont =
  atlas.fonts[atlas.indices.getOrDefault(id, 0)]

proc reserve(atlas: Atlas; width, height: int32): IVec2 =
  if atlas.cursor.x + width + glyphPadding > atlas.size:
    atlas.cursor = ivec2(0, atlas.cursor.y + atlas.rowHeight + glyphPadding)
    atlas.rowHeight = 0
  if atlas.cursor.y + height > atlas.size:
    raise newException(ResourceExhaustedError, "Glyph atlas is full")
  result = atlas.cursor
  atlas.cursor.x += width + glyphPadding
  atlas.rowHeight = max(atlas.rowHeight, height)

proc scaleFor(font: LoadedFont; pixelSize: float32): float32 =
  scaleForPixelHeight(addr font.info, pixelSize)

proc bake(atlas: Atlas; font: LoadedFont; codepoint: int32; sizeIndex: int): BakedGlyph =
  let key: GlyphKey = (codepoint, sizeIndex)
  if key in font.glyphs:
    return font.glyphs[key]
  let scale = font.scaleFor(font.sizes[sizeIndex] * atlas.scale)
  var x0, y0, x1, y1: cint
  getCodepointBitmapBox(addr font.info, codepoint.cint, scale, scale, addr x0, addr y0, addr x1, addr y1)
  let width = x1 - x0
  let height = y1 - y0
  result = BakedGlyph(offset: vec2(x0.float32, y0.float32), size: vec2(width.float32, height.float32))
  if width > 0 and height > 0:
    let origin = atlas.reserve(width, height)
    let output = addr atlas.pixels[origin.y * atlas.size + origin.x]
    makeCodepointBitmap(addr font.info, cast[ptr uint8](output), width, height, atlas.size.cint, scale, scale, codepoint.cint)
    result.uv0 = vec2(origin.x.float32, origin.y.float32) / atlas.size.float32
    result.uv1 = vec2((origin.x + width).float32, (origin.y + height).float32) / atlas.size.float32
    atlas.dirty = true
  font.glyphs[key] = result

proc prepare*(atlas: Atlas; scale: float32) =
  if scale == atlas.scale:
    return
  atlas.scale = scale
  atlas.reset()
  for font in atlas.fonts:
    for sizeIndex in 0 ..< font.sizes.len:
      for codepoint in bakedRunes:
        discard atlas.bake(font, codepoint.int32, sizeIndex)
      if findGlyphIndex(addr font.info, ellipsisRune) != 0:
        discard atlas.bake(font, ellipsisRune, sizeIndex)

proc sizeIndexFor(font: LoadedFont; size: float32): int =
  for index, baked in font.sizes:
    if baked >= size:
      return index
  font.sizes.high

proc lineMetrics*(atlas: Atlas; id: FontId; size: float32): LineMetrics =
  let font = atlas.font(id)
  var ascent, descent, lineGap: cint
  getFontVMetrics(addr font.info, addr ascent, addr descent, addr lineGap)
  let scale = font.scaleFor(size)
  LineMetrics(ascent: ascent.float32 * scale, descent: descent.float32 * scale, lineGap: lineGap.float32 * scale)

proc kerning*(atlas: Atlas; id: FontId; left, right: Rune; size: float32): float32 =
  let font = atlas.font(id)
  getCodepointKernAdvance(addr font.info, left.cint, right.cint).float32 * font.scaleFor(size)

proc advance(font: LoadedFont; rune: Rune; size: float32): float32 =
  var advance, bearing: cint
  getCodepointHMetrics(addr font.info, rune.cint, addr advance, addr bearing)
  advance.float32 * font.scaleFor(size)

proc measure*(atlas: Atlas; id: FontId; text: string; size: float32): float32 =
  let font = atlas.font(id)
  var previous = Rune(0)
  for rune in text.runes:
    if previous.int32 != 0:
      result += atlas.kerning(id, previous, rune, size)
    result += font.advance(rune, size)
    previous = rune

proc glyph*(atlas: Atlas; id: FontId; rune: Rune; size: float32): Glyph =
  let font = atlas.font(id)
  let sizeIndex = font.sizeIndexFor(size)
  let baked = atlas.bake(font, rune.int32, sizeIndex)
  let ratio = size / font.sizes[sizeIndex]
  Glyph(
    uv0: baked.uv0,
    uv1: baked.uv1,
    size: baked.size * ratio,
    offset: baked.offset * ratio,
    advance: font.advance(rune, size * atlas.scale),
    exact: ratio == 1
  )

proc ellipsisFor*(atlas: Atlas; id: FontId): string =
  if findGlyphIndex(addr atlas.font(id).info, ellipsisRune) != 0: "\u2026" else: "..."

proc shape*(atlas: Atlas; id: FontId; text: string; size: float32): TextShape =
  let metrics = atlas.lineMetrics(id, size)
  result.height = metrics.ascent - metrics.descent
  result.lineAdvance = result.height + metrics.lineGap
  result.ellipsis = atlas.ellipsisFor(id)
  result.ellipsisWidth = atlas.measure(id, result.ellipsis, size)
  let font = atlas.font(id)
  var x: float32
  var previous = Rune(0)
  var offset = 0
  for rune in text.runes:
    if previous.int32 != 0:
      x += atlas.kerning(id, previous, rune, size)
    result.offsets.add offset
    result.positions.add x
    result.kinds.add(if rune == Rune(10): newline elif rune.isWhiteSpace: space else: letter)
    x += font.advance(rune, size)
    offset += rune.size
    previous = rune
  result.offsets.add offset
  result.positions.add x

proc width*(shape: TextShape): float32 =
  if shape.positions.len > 0: shape.positions[^1] else: 0

proc span(shape: TextShape; first, last: int): float32 =
  shape.positions[last] - shape.positions[first]

proc exceeds(length, width: float32): bool =
  length > width + widthTolerance

proc trimEnd(shape: TextShape; first, last: int): int =
  result = last
  while result > first and shape.kinds[result - 1] == space:
    dec result

proc truncate(shape: TextShape; line: var TextLine; width: float32) =
  var last = line.last
  while last > line.first and exceeds(shape.span(line.first, last) + shape.ellipsisWidth, width):
    dec last
  last = shape.trimEnd(line.first, last)
  if shape.ellipsisWidth <= width:
    line.last = last
    line.ellipsis = true
  else:
    line.last = line.first
  line.width = shape.span(line.first, line.last) + (if line.ellipsis: shape.ellipsisWidth else: 0)

proc wrapLines*(shape: TextShape; width: float32; wrap: bool; maxLines: int; ellipsis: bool): seq[TextLine] =
  let count = shape.kinds.len
  var start = 0
  while true:
    var stop = start
    while stop < count and shape.kinds[stop] != newline:
      inc stop
    var last = stop
    var next = stop + 1
    if wrap:
      var breakAt = -1
      var index = start
      while index < stop:
        if shape.kinds[index] == space:
          breakAt = index
        elif exceeds(shape.span(start, index + 1), width) and index > start:
          if breakAt > start:
            last = breakAt
            next = breakAt
          else:
            last = index
            next = index
          break
        inc index
    last = shape.trimEnd(start, last)
    var line = TextLine(first: start, last: last, width: shape.span(start, last))
    if wrap:
      while next < count and shape.kinds[next] == space:
        inc next
    let more = next < count or (next == count and stop < count)
    let clamped = maxLines > 0 and result.len + 1 == maxLines and more
    if ellipsis and (clamped or (not wrap and exceeds(line.width, width))):
      shape.truncate(line, width)
    result.add line
    if clamped or not more:
      break
    start = next

proc size*(shape: TextShape; lines: openArray[TextLine]): tuple[width, height: float32] =
  for line in lines:
    result.width = max(result.width, line.width)
  if lines.len > 0:
    result.height = shape.height + shape.lineAdvance * float32(lines.len - 1)
