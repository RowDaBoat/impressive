{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
import std/hashes
import std/tables
import std/unicode
import vmath
import truetype
import image
import colr
import systemfonts

const
  atlasSize* = 1024
  colorPageSize = 256
  glyphPadding = 1
  bakedRunes = 32 .. 126
  ellipsisRune = 0x2026
  missingRune = 0x3F'i32
  zeroWidthJoiner = Rune(0x200D)
  widthTolerance = 0.01'f32

type
  FontId* = distinct Hash

  Font* = object
    id*: FontId
    data*: string
    face*: int
    sizes*: seq[float32]

  Glyph* = object
    atlasOrigin*, atlasSize*: Vec2
    size*: Vec2
    offset*: Vec2
    advance*: float32
    exact*: bool
    color*: bool

  TextUnit* = object
    rune*: Rune
    stop*: int
    runes*: int
    glyph*: Glyph
    joined*: bool

  ShapedGlyph* = object
    glyph*: Glyph
    kerning*: float32

  BakedGlyph = object
    origin: IVec2
    size: Vec2
    offset: Vec2
    advance: float32
    missing: bool
    found: bool

  GlyphKey = tuple[codepoint: int32, size: float32]

  ClusterKey = tuple[cluster: string, size: float32]

  SourceKey = tuple[codepoint: int32, language: string]

  ShapeKey = tuple[font: FontId, size: float32, language, text: string]

  FontFile = ref object
    data: string

  LoadedFont = ref object
    file: FontFile
    info: Fontinfo
    sizes: seq[float32]
    emPerHeight: float32
    ascent, descent, lineGap: float32
    glyphs: Table[GlyphKey, BakedGlyph]
    sources: Table[SourceKey, LoadedFont]
    resolved: Table[GlyphKey, Glyph]

  Region* = object
    x*, y*, width*, height*: int

  Page* = ref object
    size*: int
    maxSize*: int
    channels*: int
    pixels*: seq[uint8]
    dirty*: bool
    resized*: bool
    region*: Region
    cursor: IVec2
    rowHeight: int32

  Atlas* = ref object
    alpha*: Page
    color*: Page
    scale: float32
    fonts: seq[LoadedFont]
    indices: Table[FontId, int]
    fallbacks: seq[LoadedFont]
    languages: Table[string, seq[LoadedFont]]
    systemFonts: bool
    systemLanguage: string
    systemFiles: Table[string, FontFile]
    systemFaces: Table[SystemFace, LoadedFont]
    loadedSystemFaces: seq[LoadedFont]
    languageFaces: Table[string, LoadedFont]
    rasterizer: ColorRasterizer
    clusters: Table[ClusterKey, BakedGlyph]
    shapes: Table[ShapeKey, TextShape]
    previousShapes: Table[ShapeKey, TextShape]
    images*: seq[Image]
    imageIndices: Table[ImageId, int]
    freeImages: seq[int]
    addedImages*: seq[int]
    removedImages*: seq[int]
    attachedImages*: seq[(int, uint64, bool)]

  LineMetrics* = object
    ascent*, descent*, lineGap*: float32

  RuneKind* = enum
    letter, space, newline, continuation

  TextShape* = ref object
    offsets*: seq[int]
    positions*: seq[float32]
    kinds*: seq[RuneKind]
    glyphs*: seq[ShapedGlyph]
    ascents*: seq[float32]
    descents*: seq[float32]
    ascent*: float32
    descent*: float32
    lineGap*: float32
    ellipsis*: string
    ellipsisWidth*: float32
    ellipsisGlyphs*: seq[ShapedGlyph]

  TextLine* = object
    first*, last*: int
    width*: float32
    top*, height*: float32
    textTop*: float32
    ascent*, descent*: float32
    ellipsis*: bool


proc `==`*(a, b: FontId): bool {.borrow.}


proc hash*(id: FontId): Hash {.borrow.}


proc newPage(size, maxSize, channels: int): Page =
  Page(size: size, maxSize: max(size, maxSize), channels: channels)


proc whiteUv*(atlas: Atlas): Vec2 =
  vec2(1, 1) / atlas.alpha.size.float32


proc markDirty(page: Page; origin: IVec2; width, height: int32) =
  let region = Region(x: origin.x.int, y: origin.y.int, width: width.int, height: height.int)

  if page.dirty:
    let right = max(page.region.x + page.region.width, region.x + region.width)
    let bottom = max(page.region.y + page.region.height, region.y + region.height)
    page.region.x = min(page.region.x, region.x)
    page.region.y = min(page.region.y, region.y)
    page.region.width = right - page.region.x
    page.region.height = bottom - page.region.y
    return

  page.region = region
  page.dirty = true


proc clean*(page: Page) =
  page.dirty = false
  page.resized = false


proc reset(page: Page; reserved: int32) =
  page.pixels = newSeq[uint8](page.size * page.size * page.channels)
  page.cursor = ivec2(reserved + glyphPadding, 0)
  page.rowHeight = reserved
  page.resized = true
  page.markDirty(ivec2(0, 0), page.size.int32, page.size.int32)


proc grow(page: Page): bool =
  let size = page.size * 2

  if size > page.maxSize:
    return false

  var pixels = newSeq[uint8](size * size * page.channels)
  let row = page.size * page.channels

  for y in 0 ..< page.size:
    copyMem(addr pixels[y * size * page.channels], addr page.pixels[y * row], row)

  page.pixels = move pixels
  page.size = size
  page.resized = true
  page.markDirty(ivec2(0, 0), size.int32, size.int32)
  true


proc reserve(page: Page; width, height: int32; origin: var IVec2): bool =
  if page.cursor.x + width + glyphPadding > page.size:
    page.cursor = ivec2(0, page.cursor.y + page.rowHeight + glyphPadding)
    page.rowHeight = 0

  while page.cursor.y + height > page.size or width + glyphPadding > page.size:
    if not page.grow():
      return false

  origin = page.cursor
  page.cursor.x += width + glyphPadding
  page.rowHeight = max(page.rowHeight, height)
  true


proc reset(atlas: Atlas) =
  atlas.alpha.reset(2)

  for y in 0 ..< 2:
    for x in 0 ..< 2:
      atlas.alpha.pixels[y * atlas.alpha.size + x] = 255

  atlas.color.reset(0)
  atlas.clusters.clear()
  atlas.shapes.clear()
  atlas.previousShapes.clear()

  for font in atlas.fonts:
    font.glyphs.clear()
    font.resolved.clear()

  for font in atlas.loadedSystemFaces:
    font.glyphs.clear()


proc toSize*(size: SomeNumber): float32 =
  size.float32


proc fontFace*(data: string; face: int; sizes: varargs[float32, toSize]): Font =
  let fontSizes = if sizes.len > 0: @sizes else: @[16'f32]
  result = Font(id: FontId(hash((data, face))), data: data, face: face, sizes: fontSizes)
  result.sizes.sort()


proc font*(data: string; sizes: varargs[float32, toSize]): Font =
  fontFace(data, 0, sizes)


proc openFace(file: FontFile; face: int): LoadedFont =
  if file.data.len < 12:
    return nil

  let bytes = cast[ptr uint8](file.data.cstring)
  let offset = getFontOffsetForIndex(bytes, face.cint)

  if offset < 0:
    return nil

  result = LoadedFont(file: file)

  if initFont(addr result.info, bytes, offset) == 0:
    return nil

  result.emPerHeight = scaleForPixelHeight(addr result.info, 1) / scaleForMappingEmToPixels(addr result.info, 1)
  var ascent, descent, lineGap: cint
  getFontVMetrics(addr result.info, addr ascent, addr descent, addr lineGap)
  result.ascent = ascent.float32
  result.descent = descent.float32
  result.lineGap = lineGap.float32


proc load(font: Font): LoadedFont =
  result = FontFile(data: font.data).openFace(font.face)

  if result.isNil:
    raise newException(ValueError, "Invalid font data")

  result.sizes = font.sizes


proc add(atlas: Atlas; font: Font): LoadedFont =
  if font.id notin atlas.indices:
    atlas.indices[font.id] = atlas.fonts.len
    atlas.fonts.add font.load()

  atlas.fonts[atlas.indices[font.id]]


proc add*(atlas: Atlas; image: Image) =
  if image.id in atlas.imageIndices:
    return

  if atlas.freeImages.len == 0:
    atlas.freeImages.add atlas.images.len
    atlas.images.add Image()

  let index = atlas.freeImages.pop
  atlas.images[index] = image
  atlas.imageIndices[image.id] = index
  atlas.addedImages.add index


proc remove*(atlas: Atlas; image: Image) =
  if image.id notin atlas.imageIndices:
    return

  let index = atlas.imageIndices[image.id]
  atlas.imageIndices.del image.id
  atlas.images[index] = Image()
  atlas.freeImages.add index
  atlas.removedImages.add index


proc attach*(atlas: Atlas; image: Image; handle: uint64; animated = true) =
  assert image.native
  atlas.add(image)
  atlas.attachedImages.add (atlas.imageIndices[image.id], handle, animated)


proc newAtlas*(
  fonts: openArray[Font];
  images: openArray[Image] = [];
  fallbacks: openArray[Font] = [];
  languages: openArray[(string, seq[Font])] = [];
  emoji = Font();
  colorGlyphs: ColorRasterizer = nil;
  systemFonts = true;
  size = atlasSize;
  maxSize = atlasSize
): Atlas =
  result = Atlas(
    alpha: newPage(size, maxSize, 1),
    color: newPage(colorPageSize, maxSize, 4),
    rasterizer: colorGlyphs,
    systemFonts: systemFonts,
    systemLanguage: defaultCjkLanguage()
  )

  for image in images:
    result.add(image)

  for font in fonts:
    discard result.add(font)

  for font in fallbacks:
    result.fallbacks.add result.add(font)

  for (language, chain) in languages:
    for font in chain:
      result.languages.mgetOrPut(language, @[]).add result.add(font)

  if result.rasterizer.isNil and emoji.data.len > 0:
    result.rasterizer = colrRasterizer(emoji.data)

  result.reset()


proc imageIndex*(atlas: Atlas; id: ImageId): int =
  atlas.imageIndices.getOrDefault(id, -1)


proc hasFonts*(atlas: Atlas): bool =
  atlas.fonts.len > 0


proc font(atlas: Atlas; id: FontId): LoadedFont =
  atlas.fonts[atlas.indices.getOrDefault(id, 0)]


proc scaleFor(font: LoadedFont; pixelSize: float32): float32 =
  scaleForPixelHeight(addr font.info, pixelSize)


proc emOf(font: LoadedFont; size: float32): float32 =
  size * font.emPerHeight


proc emScale(font: LoadedFont; em: float32): float32 =
  scaleForMappingEmToPixels(addr font.info, em)


proc has(font: LoadedFont; codepoint: int32): bool =
  findGlyphIndex(addr font.info, codepoint.cint) != 0


proc isIgnorable(rune: Rune): bool =
  let codepoint = rune.int32
  codepoint < 0x20 or codepoint in 0x200B'i32 .. 0x200F'i32 or codepoint in 0x2028'i32 .. 0x202E'i32 or
    codepoint in 0x2060'i32 .. 0x206F'i32 or codepoint in 0xFE00'i32 .. 0xFE0F'i32 or codepoint == 0xFEFF or
    codepoint in 0xE0000'i32 .. 0xE0FFF'i32


proc extendsCluster(rune: Rune): bool =
  let codepoint = rune.int32
  codepoint in 0xFE00'i32 .. 0xFE0F'i32 or codepoint in 0x1F3FB'i32 .. 0x1F3FF'i32 or codepoint == 0x20E3 or
    codepoint in 0xE0020'i32 .. 0xE007F'i32


proc isRegional(rune: Rune): bool =
  rune.int32 in 0x1F1E6'i32 .. 0x1F1FF'i32


proc runeAt(text: string; index: var int): Rune =
  fastRuneAt(text, index, result, true)


proc extendedEnd(text: string; start: int): int =
  result = start

  while result < text.len:
    var next = result
    let rune = text.runeAt(next)

    if rune.extendsCluster:
      result = next
    elif rune == zeroWidthJoiner and next < text.len:
      discard text.runeAt(next)
      result = next
    else:
      return


proc clusterEnd*(text: string; start: int): int =
  var index = start
  let rune = text.runeAt(index)

  if rune.isRegional and index < text.len:
    var next = index

    if text.runeAt(next).isRegional:
      return next

  text.extendedEnd(index)


proc firstWith(fonts: openArray[LoadedFont]; codepoint: int32): LoadedFont =
  for font in fonts:
    if font.has(codepoint):
      return font


proc draws(font: LoadedFont; codepoint: int32): bool =
  if font.isNil:
    return false

  let glyph = findGlyphIndex(addr font.info, codepoint.cint)

  if glyph == 0:
    return false

  Rune(codepoint).isWhiteSpace or isGlyphEmpty(addr font.info, glyph) == 0


proc firstDrawing(fonts: openArray[LoadedFont]; codepoint: int32): LoadedFont =
  for font in fonts:
    if font.draws(codepoint):
      return font


proc readFontFile(path: string): FontFile =
  try:
    FontFile(data: readFile(path))
  except IOError:
    nil


proc systemFile(atlas: Atlas; path: string): FontFile =
  if path notin atlas.systemFiles:
    atlas.systemFiles[path] = readFontFile(path)

  atlas.systemFiles[path]


proc openSystemFace(atlas: Atlas; face: SystemFace): LoadedFont =
  let file = atlas.systemFile(face.path)

  if file.isNil:
    return nil

  result = file.openFace(face.index)

  if not result.isNil:
    atlas.loadedSystemFaces.add result


proc systemFace(atlas: Atlas; face: SystemFace): LoadedFont =
  if face notin atlas.systemFaces:
    atlas.systemFaces[face] = atlas.openSystemFace(face)

  atlas.systemFaces[face]


proc firstDrawing(atlas: Atlas; faces: openArray[SystemFace]; codepoint: int32): LoadedFont =
  for face in faces:
    let font = atlas.systemFace(face)

    if font.draws(codepoint):
      return font


proc languageFace(atlas: Atlas; codepoint: int32; language: string): LoadedFont =
  if language.len == 0:
    return nil

  if language notin atlas.languageFaces:
    atlas.languageFaces[language] = atlas.firstDrawing(systemCandidates(Rune(codepoint), language), codepoint)

  atlas.languageFaces[language]


proc systemSource(atlas: Atlas; codepoint: int32; language: string): LoadedFont =
  if not atlas.systemFonts or Rune(codepoint).isPrivateUse:
    return nil

  let cjkLanguage = cjkLanguageOf(Rune(codepoint), language, atlas.systemLanguage)
  let preferred = atlas.languageFace(codepoint, cjkLanguage)

  if preferred.draws(codepoint):
    return preferred

  result = atlas.loadedSystemFaces.firstDrawing(codepoint)

  if result.isNil:
    result = atlas.firstDrawing(systemCandidates(Rune(codepoint), cjkLanguage), codepoint)


proc findSource(atlas: Atlas; font: LoadedFont; codepoint: int32; language: string): LoadedFont =
  if language in atlas.languages:
    result = atlas.languages[language].firstWith(codepoint)

  if result.isNil:
    result = atlas.fallbacks.firstWith(codepoint)

  if result.isNil:
    result = atlas.systemSource(codepoint, language)

  if result.isNil:
    result = font


proc source(atlas: Atlas; font: LoadedFont; codepoint: int32; language: string): LoadedFont =
  if font.has(codepoint):
    return font

  let key: SourceKey = (codepoint, language)

  if key notin font.sources:
    font.sources[key] = atlas.findSource(font, codepoint, language)

  font.sources[key]


proc bake(atlas: Atlas; font: LoadedFont; codepoint: int32; em: float32): BakedGlyph =
  let key: GlyphKey = (codepoint, em)

  if key in font.glyphs:
    return font.glyphs[key]

  let page = atlas.alpha
  let scale = font.emScale(em * atlas.scale)
  var x0, y0, x1, y1: cint
  getCodepointBitmapBox(addr font.info, codepoint.cint, scale, scale, addr x0, addr y0, addr x1, addr y1)
  let width = x1 - x0
  let height = y1 - y0
  result = BakedGlyph(offset: vec2(x0.float32, y0.float32), size: vec2(width.float32, height.float32), found: true)

  if width > 0 and height > 0:
    if not page.reserve(width, height, result.origin):
      return BakedGlyph(missing: true)

    let output = addr page.pixels[result.origin.y * page.size + result.origin.x]
    makeCodepointBitmap(
      addr font.info,
      cast[ptr uint8](output),
      width,
      height,
      page.size.cint,
      scale,
      scale,
      codepoint.cint
    )
    page.markDirty(result.origin, width, height)

  font.glyphs[key] = result


proc store(page: Page; glyph: ColorGlyph; origin: IVec2) =
  let row = glyph.width * page.channels

  for y in 0 ..< glyph.height:
    let target = ((origin.y + y) * page.size + origin.x) * page.channels
    copyMem(addr page.pixels[target], unsafeAddr glyph.pixels[y * glyph.width], row)

  page.markDirty(origin, glyph.width.int32, glyph.height.int32)


proc bakeColor(atlas: Atlas; cluster: string; size: float32): BakedGlyph =
  var glyph: ColorGlyph

  if not atlas.rasterizer(cluster, size * atlas.scale, glyph):
    return

  result = BakedGlyph(
    offset: glyph.offset,
    size: vec2(glyph.width.float32, glyph.height.float32),
    advance: glyph.advance,
    found: true
  )

  if glyph.width <= 0 or glyph.height <= 0:
    return

  if not atlas.color.reserve(glyph.width.int32, glyph.height.int32, result.origin):
    return BakedGlyph(missing: true, found: true)

  atlas.color.store(glyph, result.origin)


proc colorBaked(atlas: Atlas; cluster: string; size: float32): BakedGlyph =
  if atlas.rasterizer.isNil:
    return

  let key: ClusterKey = (cluster, size)

  if key notin atlas.clusters:
    atlas.clusters[key] = atlas.bakeColor(cluster, size)

  atlas.clusters[key]


proc bakeSize(atlas: Atlas; font: LoadedFont; size: float32) =
  for codepoint in bakedRunes:
    discard atlas.bake(font, codepoint.int32, font.emOf(size))

  if font.has(ellipsisRune):
    discard atlas.bake(font, ellipsisRune, font.emOf(size))


proc prepare*(atlas: Atlas; scale: float32) =
  if scale == atlas.scale:
    return

  atlas.scale = scale
  atlas.reset()

  for font in atlas.fonts:
    for size in font.sizes:
      atlas.bakeSize(font, size)


proc sizeIndexFor(font: LoadedFont; size: float32): int =
  for index, baked in font.sizes:
    if baked >= size:
      return index

  font.sizes.high


proc lineMetrics*(atlas: Atlas; id: FontId; size: float32): LineMetrics =
  let font = atlas.font(id)
  let scale = font.scaleFor(size)
  LineMetrics(ascent: font.ascent * scale, descent: font.descent * scale, lineGap: font.lineGap * scale)


proc kerningUnits(
  atlas: Atlas;
  font: LoadedFont;
  left, right: Rune;
  language: string
): tuple[source: LoadedFont, units: float32] =
  result.source = atlas.source(font, left.int32, language)

  if result.source != atlas.source(font, right.int32, language):
    return

  result.units = getCodepointKernAdvance(addr result.source.info, left.cint, right.cint).float32


proc kerning*(atlas: Atlas; id: FontId; left, right: Rune; size: float32; language = ""): float32 =
  let font = atlas.font(id)
  let kerning = atlas.kerningUnits(font, left, right, language)
  kerning.units * kerning.source.emScale(font.emOf(size))


proc advance(font: LoadedFont; rune: Rune; em: float32): float32 =
  var advance, bearing: cint
  getCodepointHMetrics(addr font.info, rune.cint, addr advance, addr bearing)
  advance.float32 * font.emScale(em)


proc advance(atlas: Atlas; font: LoadedFont; rune: Rune; size: float32; language: string): float32 =
  atlas.source(font, rune.int32, language).advance(rune, font.emOf(size))


proc measure*(atlas: Atlas; id: FontId; text: string; size: float32; language = ""): float32 =
  let font = atlas.font(id)
  var previous = Rune(0)

  for rune in text.runes:
    if previous.int32 != 0:
      result += atlas.kerning(id, previous, rune, size, language)

    result += atlas.advance(font, rune, size, language)
    previous = rune


proc toGlyph(baked: BakedGlyph; ratio: float32): Glyph =
  Glyph(
    atlasOrigin: vec2(baked.origin.x.float32, baked.origin.y.float32),
    atlasSize: baked.size,
    size: baked.size * ratio,
    offset: baked.offset * ratio,
    exact: ratio == 1
  )


proc missingGlyph(atlas: Atlas; font: LoadedFont; bakedSize, ratio: float32): Glyph =
  result = atlas.bake(font, missingRune, font.emOf(bakedSize)).toGlyph(ratio)


proc colorGlyph(atlas: Atlas; font: LoadedFont; cluster: string; size: float32; glyph: var Glyph): bool =
  let bakedSize = font.sizes[font.sizeIndexFor(size)]
  let ratio = size / bakedSize
  let baked = atlas.colorBaked(cluster, bakedSize)

  if not baked.found:
    return false

  glyph = if baked.missing: atlas.missingGlyph(font, bakedSize, ratio) else: baked.toGlyph(ratio)
  glyph.color = not baked.missing
  glyph.advance = baked.advance * ratio
  true


proc resolveGlyph(atlas: Atlas; font: LoadedFont; rune: Rune; size: float32; language: string): Glyph =
  if rune.isIgnorable:
    return

  if not font.has(rune.int32) and atlas.colorGlyph(font, rune.toUTF8, size, result):
    return

  let bakedSize = font.sizes[font.sizeIndexFor(size)]
  let ratio = size / bakedSize
  let baked = atlas.bake(atlas.source(font, rune.int32, language), rune.int32, font.emOf(bakedSize))
  result = if baked.missing: atlas.missingGlyph(font, bakedSize, ratio) else: baked.toGlyph(ratio)
  result.advance = atlas.advance(font, rune, size * atlas.scale, language)


proc glyph*(atlas: Atlas; id: FontId; rune: Rune; size: float32; language = ""): Glyph =
  let font = atlas.font(id)

  if language.len > 0:
    return atlas.resolveGlyph(font, rune, size, language)

  let key: GlyphKey = (rune.int32, size)

  font.resolved.withValue(key, found):
    return found[]

  result = atlas.resolveGlyph(font, rune, size, language)
  font.resolved[key] = result


proc unitAt*(atlas: Atlas; id: FontId; text: string; start: int; size: float32; language = ""): TextUnit =
  var next = start
  result.rune = text.runeAt(next)
  let stop = text.clusterEnd(start)

  if stop > next and atlas.colorGlyph(atlas.font(id), text[start ..< stop], size, result.glyph):
    result.stop = stop
    result.runes = text[start ..< stop].runeLen
    result.joined = true
    return

  result.stop = next
  result.runes = 1
  result.glyph = atlas.glyph(id, result.rune, size, language)
  result.joined = result.glyph.color or result.rune.isIgnorable


proc ellipsisFor*(atlas: Atlas; id: FontId): string =
  if findGlyphIndex(addr atlas.font(id).info, ellipsisRune) != 0: "…" else: "..."


proc kindOf(rune: Rune): RuneKind =
  if rune == Rune(10):
    return newline

  if rune.isWhiteSpace:
    return space

  letter


proc extent(
  atlas: Atlas;
  font: LoadedFont;
  unit: TextUnit;
  size, scale: float32;
  language: string
): tuple[ascent, descent: float32] =
  if unit.glyph.color:
    return (-unit.glyph.offset.y / scale, -(unit.glyph.offset.y + unit.glyph.size.y) / scale)

  if unit.rune.isIgnorable:
    return

  let source = atlas.source(font, unit.rune.int32, language)
  let emScale = source.emScale(font.emOf(size))
  (source.ascent * emScale, source.descent * emScale)


proc shapeRun(atlas: Atlas; id: FontId; text: string; size: float32; language: string): TextShape =
  result = TextShape(
    offsets: newSeqOfCap[int](text.len + 1),
    positions: newSeqOfCap[float32](text.len + 1),
    kinds: newSeqOfCap[RuneKind](text.len),
    glyphs: newSeqOfCap[ShapedGlyph](text.len),
    ascents: newSeqOfCap[float32](text.len),
    descents: newSeqOfCap[float32](text.len)
  )
  let font = atlas.font(id)
  let scale = if atlas.scale > 0: atlas.scale else: 1
  var x: float32
  var previous = Rune(0)
  var offset = 0

  while offset < text.len:
    let unit = atlas.unitAt(id, text, offset, size, language)
    var kerning = 0'f32

    if previous.int32 != 0 and not unit.joined:
      let units = atlas.kerningUnits(font, previous, unit.rune, language)
      x += units.units * units.source.emScale(font.emOf(size))
      kerning = units.units * units.source.emScale(font.emOf(size * scale))

    let fit = atlas.extent(font, unit, size, scale, language)
    result.ascents.add fit.ascent
    result.descents.add fit.descent
    result.offsets.add offset
    result.positions.add x
    result.kinds.add unit.rune.kindOf
    result.glyphs.add ShapedGlyph(glyph: unit.glyph, kerning: kerning)
    x += unit.glyph.advance / scale
    var index = offset + unit.rune.size

    while index < unit.stop:
      result.offsets.add index
      result.positions.add x
      result.kinds.add continuation
      result.glyphs.add ShapedGlyph()
      result.ascents.add 0
      result.descents.add 0
      index += text.runeLenAt(index)

    previous = if unit.joined: Rune(0) else: unit.rune
    offset = unit.stop

  result.offsets.add offset
  result.positions.add x


proc shapeText(atlas: Atlas; id: FontId; text: string; size: float32; language: string): TextShape =
  let metrics = atlas.lineMetrics(id, size)
  result = atlas.shapeRun(id, text, size, language)
  result.ascent = metrics.ascent
  result.descent = metrics.descent
  result.lineGap = metrics.lineGap
  result.ellipsis = atlas.ellipsisFor(id)
  result.ellipsisWidth = atlas.measure(id, result.ellipsis, size)
  result.ellipsisGlyphs = atlas.shapeRun(id, result.ellipsis, size, language).glyphs


proc shape*(atlas: Atlas; id: FontId; text: string; size: float32; language = ""): TextShape =
  let key: ShapeKey = (id, size, language, text)
  result = atlas.shapes.getOrDefault(key)

  if not result.isNil:
    return

  if not atlas.previousShapes.pop(key, result):
    result = atlas.shapeText(id, text, size, language)

  atlas.shapes[key] = result


proc retireShapes*(atlas: Atlas) =
  swap(atlas.shapes, atlas.previousShapes)
  atlas.shapes.clear()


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


proc clusterBoundary(shape: TextShape; index: int): int =
  result = index

  while result < shape.kinds.len and shape.kinds[result] == continuation:
    inc result


proc truncate(shape: TextShape; line: var TextLine; width: float32) =
  var last = line.last

  while last > line.first and exceeds(shape.span(line.first, last) + shape.ellipsisWidth, width):
    dec last

  last = shape.trimEnd(line.first, shape.clusterBoundary(last))

  if shape.ellipsisWidth <= width:
    line.last = last
    line.ellipsis = true
  else:
    line.last = line.first

  line.width = shape.span(line.first, line.last) + (if line.ellipsis: shape.ellipsisWidth else: 0)


proc fit(shape: TextShape; line: var TextLine; previous: openArray[TextLine]) =
  line.ascent = shape.ascent
  line.descent = shape.descent

  for index in line.first ..< line.last:
    line.ascent = max(line.ascent, shape.ascents[index])
    line.descent = min(line.descent, shape.descents[index])

  if previous.len > 0:
    let above = previous[^1]
    line.top = above.top + above.height + shape.lineGap

  line.height = line.ascent - line.descent
  line.textTop = line.top


proc wrapPoint(shape: TextShape; start, stop: int; width: float32): tuple[last, next: int] =
  result = (stop, stop + 1)
  var breakAt = -1
  var index = start

  while index < stop:
    if shape.kinds[index] == space:
      breakAt = index
    elif exceeds(shape.span(start, index + 1), width) and index > start:
      let wrapAt = if breakAt > start: breakAt else: index
      return (wrapAt, wrapAt)

    inc index


proc skipSpaces(shape: TextShape; index: int): int =
  result = index

  while result < shape.kinds.len and shape.kinds[result] == space:
    inc result


proc paragraphEnd(shape: TextShape; start: int): int =
  result = start

  while result < shape.kinds.len and shape.kinds[result] != newline:
    inc result


proc wrapLines*(shape: TextShape; width: float32; wrap: bool; maxLines: int; ellipsis: bool): seq[TextLine] =
  if wrap and width <= 0:
    return shape.wrapLines(Inf, false, maxLines, false)

  let count = shape.kinds.len
  var start = 0
  var stop = -1

  while true:
    if stop < start:
      stop = shape.paragraphEnd(start)

    var last = stop
    var next = stop + 1

    if wrap:
      (last, next) = shape.wrapPoint(start, stop, width)

    last = shape.trimEnd(start, last)
    var line = TextLine(first: start, last: last, width: shape.span(start, last))

    if wrap:
      next = shape.skipSpaces(next)

    let more = next < count or (next == count and stop < count)
    let clamped = maxLines > 0 and result.len + 1 == maxLines and more

    if ellipsis and (clamped or (not wrap and exceeds(line.width, width))):
      shape.truncate(line, width)

    shape.fit(line, result)
    result.add line

    if clamped or not more:
      break

    start = next


proc space*(shape: TextShape; lines: var seq[TextLine]; height: float32) =
  let lead = (height - shape.ascent + shape.descent) / 2

  for index, line in lines.mpairs:
    line.top = index.float32 * height
    line.height = height
    line.textTop = line.top + lead
    line.ascent = shape.ascent
    line.descent = shape.descent


proc size*(shape: TextShape; lines: openArray[TextLine]): tuple[width, height: float32] =
  for line in lines:
    result.width = max(result.width, line.width)

  if lines.len > 0:
    result.height = lines[^1].top + lines[^1].height


{.pop.}
