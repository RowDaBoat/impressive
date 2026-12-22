{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/tables
import std/unicode
import chroma
import vmath
import truetype

type
  ColorGlyph* = object
    width*, height*: int
    pixels*: seq[ColorRGBA]
    offset*: Vec2
    advance*: float32

  ColorRasterizer* = proc (cluster: string; pixelSize: float32; glyph: var ColorGlyph): bool

  Layer = object
    glyph: int
    color: ColorRGBA
    foreground: bool

  Ligature = object
    glyph: int
    components: seq[int]

  ColrFont = ref object
    data: string
    info: Fontinfo
    tables: Table[string, int]
    bases: Table[int, seq[Layer]]
    ligatures: Table[int, seq[Ligature]]


proc u16(font: ColrFont; offset: int): int =
  font.data[offset].uint8.int shl 8 or font.data[offset + 1].uint8.int


proc u32(font: ColrFont; offset: int): int =
  font.u16(offset) shl 16 or font.u16(offset + 2)


proc readTables(font: ColrFont) =
  let count = font.u16(4)

  for index in 0 ..< count:
    let record = 12 + index * 16
    font.tables[font.data[record ..< record + 4]] = font.u32(record + 8)


proc paletteColor(font: ColrFont; index: int): ColorRGBA =
  let cpal = font.tables["CPAL"]
  let records = cpal + font.u32(cpal + 8)
  let record = records + (font.u16(cpal + 12) + index) * 4
  rgba(font.data[record + 2].uint8, font.data[record + 1].uint8, font.data[record].uint8, font.data[record + 3].uint8)


proc readLayer(font: ColrFont; offset: int): Layer =
  let palette = font.u16(offset + 2)
  result.glyph = font.u16(offset)
  result.foreground = palette == 0xFFFF

  if not result.foreground:
    result.color = font.paletteColor(palette)


proc readColr(font: ColrFont) =
  if "COLR" notin font.tables or "CPAL" notin font.tables:
    return

  let colr = font.tables["COLR"]
  let bases = colr + font.u32(colr + 4)
  let layers = colr + font.u32(colr + 8)

  for index in 0 ..< font.u16(colr + 2):
    let record = bases + index * 6
    let first = font.u16(record + 2)
    var glyphLayers: seq[Layer]

    for layer in first ..< first + font.u16(record + 4):
      glyphLayers.add font.readLayer(layers + layer * 4)

    font.bases[font.u16(record)] = glyphLayers


proc coverage(font: ColrFont; offset: int): seq[int] =
  if font.u16(offset) == 1:
    for index in 0 ..< font.u16(offset + 2):
      result.add font.u16(offset + 4 + index * 2)

    return

  for index in 0 ..< font.u16(offset + 2):
    let range = offset + 4 + index * 6

    for glyph in font.u16(range) .. font.u16(range + 2):
      result.add glyph


proc readLigature(font: ColrFont; offset: int): Ligature =
  result.glyph = font.u16(offset)

  for index in 1 ..< font.u16(offset + 2):
    result.components.add font.u16(offset + 2 + index * 2)


proc readLigatureSubtable(font: ColrFont; offset: int) =
  let covered = font.coverage(offset + font.u16(offset + 2))

  for index, first in covered:
    let set = offset + font.u16(offset + 6 + index * 2)

    for ligature in 0 ..< font.u16(set):
      font.ligatures.mgetOrPut(first, @[]).add font.readLigature(set + font.u16(set + 2 + ligature * 2))


proc readSubtable(font: ColrFont; kind, offset: int) =
  if kind == 4:
    font.readLigatureSubtable(offset)
    return

  if kind == 7 and font.u16(offset + 2) == 4:
    font.readLigatureSubtable(offset + font.u32(offset + 4))


proc readGsub(font: ColrFont) =
  if "GSUB" notin font.tables:
    return

  let gsub = font.tables["GSUB"]
  let lookups = gsub + font.u16(gsub + 8)

  for index in 0 ..< font.u16(lookups):
    let lookup = lookups + font.u16(lookups + 2 + index * 2)

    for subtable in 0 ..< font.u16(lookup + 4):
      font.readSubtable(font.u16(lookup), lookup + font.u16(lookup + 6 + subtable * 2))


proc loadColr(data: string): ColrFont =
  result = ColrFont(data: data)
  let bytes = cast[ptr uint8](result.data.cstring)

  if initFont(addr result.info, bytes, getFontOffsetForIndex(bytes, 0)) == 0:
    raise newException(ValueError, "Invalid emoji font data")

  result.readTables()
  result.readColr()
  result.readGsub()


proc matches(ligature: Ligature; glyphs: openArray[int]; start: int): bool =
  if start + ligature.components.len >= glyphs.len:
    return false

  for index, component in ligature.components:
    if glyphs[start + 1 + index] != component:
      return false

  true


proc ligatureAt(font: ColrFont; glyphs: openArray[int]; index: int; ligature: var Ligature): bool =
  for candidate in font.ligatures.getOrDefault(glyphs[index]):
    if candidate.matches(glyphs, index):
      ligature = candidate
      return true


proc substitute(font: ColrFont; glyphs: seq[int]): seq[int] =
  var index = 0

  while index < glyphs.len:
    var ligature: Ligature

    if font.ligatureAt(glyphs, index, ligature):
      result.add ligature.glyph
      index += ligature.components.len + 1
    else:
      result.add glyphs[index]
      inc index


proc isVariationSelector(rune: Rune): bool =
  rune.int32 in 0xFE00'i32 .. 0xFE0F'i32


proc glyphIds(font: ColrFont; cluster: string; skipSelectors: bool): seq[int] =
  for rune in cluster.runes:
    let glyph = findGlyphIndex(addr font.info, rune.cint).int

    if glyph != 0 and not (skipSelectors and rune.isVariationSelector):
      result.add glyph


proc resolve(font: ColrFont; cluster: string): int =
  for skipSelectors in [false, true]:
    let glyphs = font.substitute(font.glyphIds(cluster, skipSelectors))

    if glyphs.len == 1 and glyphs[0] in font.bases:
      return glyphs[0]


proc blend(target: var ColorRGBA; color: ColorRGBA; coverage: uint8) =
  let source = color.a.float32 * coverage.float32 / (255 * 255)
  let destination = target.a.float32 / 255 * (1 - source)
  let alpha = source + destination

  if alpha <= 0:
    return

  proc mixed(top, bottom: uint8): uint8 =
    uint8((top.float32 * source + bottom.float32 * destination) / alpha + 0.5)

  target = rgba(mixed(color.r, target.r), mixed(color.g, target.g), mixed(color.b, target.b), uint8(alpha * 255 + 0.5))


proc drawLayer(font: ColrFont; layer: Layer; scale: float32; low: IVec2; glyph: var ColorGlyph) =
  var x0, y0, x1, y1: cint
  getGlyphBitmapBox(addr font.info, layer.glyph.cint, scale, scale, addr x0, addr y0, addr x1, addr y1)
  let width = x1 - x0
  let height = y1 - y0

  if width <= 0 or height <= 0:
    return

  var coverage = newSeq[uint8](width * height)
  makeGlyphBitmap(addr font.info, addr coverage[0], width, height, width, scale, scale, layer.glyph.cint)
  let color = if layer.foreground: rgba(0, 0, 0, 255) else: layer.color

  for y in 0 ..< height:
    for x in 0 ..< width:
      let target = (y + y0 - low.y) * glyph.width + x + x0 - low.x
      glyph.pixels[target].blend(color, coverage[y * width + x])


proc bounds(font: ColrFont; layers: openArray[Layer]; scale: float32): tuple[low, high: IVec2] =
  result.low = ivec2(int32.high, int32.high)
  result.high = ivec2(int32.low, int32.low)

  for layer in layers:
    var x0, y0, x1, y1: cint
    getGlyphBitmapBox(addr font.info, layer.glyph.cint, scale, scale, addr x0, addr y0, addr x1, addr y1)
    result.low = ivec2(min(result.low.x, x0), min(result.low.y, y0))
    result.high = ivec2(max(result.high.x, x1), max(result.high.y, y1))


proc rasterize(font: ColrFont; cluster: string; pixelSize: float32; glyph: var ColorGlyph): bool =
  let id = font.resolve(cluster)

  if id == 0:
    return false

  let scale = scaleForPixelHeight(addr font.info, pixelSize)
  let layers = font.bases[id]
  let (low, high) = font.bounds(layers, scale)
  var advance, bearing: cint
  getGlyphHMetrics(addr font.info, id.cint, addr advance, addr bearing)
  glyph = ColorGlyph(advance: advance.float32 * scale)

  if high.x <= low.x or high.y <= low.y:
    return true

  glyph.width = high.x - low.x
  glyph.height = high.y - low.y
  glyph.offset = vec2(low.x.float32, low.y.float32)
  glyph.pixels = newSeq[ColorRGBA](glyph.width * glyph.height)

  for layer in layers:
    font.drawLayer(layer, scale, low, glyph)

  true


proc colrRasterizer*(data: string): ColorRasterizer =
  let font = loadColr(data)
  result = proc (cluster: string; pixelSize: float32; glyph: var ColorGlyph): bool =
    font.rasterize(cluster, pixelSize, glyph)


{.pop.}
