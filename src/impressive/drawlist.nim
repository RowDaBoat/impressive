{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import vmath
import chroma
import curve
import transform

type
  Vertex* = object
    position*: Vec2
    uv*: Vec2
    color*: ColorRGBA
    local*: Vec2
    size*: Vec2
    radii*: Vec4
    border*: float32
    tile*: Vec4

  ClipRect* = object
    position*: Vec2
    size*: Vec2

  LayerShadow* = object
    offset*: Vec2
    deviation*: float32
    color*: Color

  Feather* = object
    area*: ClipRect
    radii*: Vec4
    widths*: Vec4

  LayerEffects* = object
    opacity*: float32
    deviation*: float32
    shadow*: LayerShadow
    innerShadow*: LayerShadow
    feather*: Feather

  BackdropMask* = object
    texture*: uint32
    flipped*: bool

  CommandKind* = enum
    draw, drawGizmos, drawStrokes, beginLayer, endLayer, backdropBlur

  ShaderKind* = enum
    boxShader, curveShader, shadowShader, gradientShader, dashedBorderShader,
    featheredBoxShader, featheredShadowShader, featheredGradientShader, featheredDashedBorderShader

  Stroke* = object
    points*: array[4, Vec2]
    startSlant*, finishSlant*: float32
    startCap*, finishCap*: float32
    halfWidth*: float32
    behind*: float32
    fade*: float32
    color*: ColorRGBA
    depths*: Vec2

  Command* = object
    case kind*: CommandKind
    of draw, drawGizmos, drawStrokes:
      indexOffset*: uint32
      indexCount*: uint32
      texture*: uint32
      shader*: ShaderKind
      clip*: ClipRect
      feather*: Feather
      vertexOffset*: uint32
      vertexCount*: uint32
      strokeOffset*: uint32
      strokeCount*: uint32
      area*: ClipRect
      painted*: ClipRect
      flipped*: bool
    of beginLayer, backdropBlur:
      region*: ClipRect
      opacity*: float32
      matrix*: Mat3
      bounds*: ClipRect
      radii*: Vec4
      deviation*: float32
      offset*: Vec2
      mask*: BackdropMask
      shadow*: LayerShadow
      innerShadow*: LayerShadow
      contentFeather*: Feather
    of endLayer:
      discard

  TextureFormat* = enum
    alpha, rgba

  TextureRegion* = object
    x*, y*, width*, height*: int

  TextureUpdate* = object
    texture*: uint32
    format*: TextureFormat
    width*, height*: int
    pixels*: ptr UncheckedArray[uint8]
    allocate*: bool
    release*: bool
    native*: bool
    animated*: bool
    handle*: uint64
    region*: TextureRegion

  CurveBox = tuple[low, high: Vec2]

  CurveStrip = object
    box: CurveBox
    first, count: int

  OpenLayer = object
    command: int
    low, high: Vec2
    reach: float32

  DrawList* = ref object
    vertices*: seq[Vertex]
    indices*: seq[uint32]
    commands*: seq[Command]
    textureUpdates*: seq[TextureUpdate]
    strokes*: seq[Stroke]
    pieces*: seq[Vec4]
    clip*: ClipRect
    feather*: Feather
    layers: seq[OpenLayer]

const
  atlasTexture* = 1'u32
  strokeSteps* = 8
  noCap* = -1'f32
  featheredShaders* = {featheredBoxShader .. featheredDashedBorderShader}
  feather = 1'f32
  edgeTolerance = 0.01'f32
  borderFade = 0.5'f32
  smallestHole = 8'f32
  curveStripLength = 64'f32
  curveStripLimit = 64


proc intersect*(a, b: ClipRect): ClipRect =
  let low = max(a.position, b.position)
  let high = min(a.position + a.size, b.position + b.size)
  ClipRect(position: low, size: max(high - low, vec2(0, 0)))


proc isEmpty*(clip: ClipRect): bool =
  clip.size.x <= 0 or clip.size.y <= 0


proc fades*(feather: Feather): bool =
  feather.widths != vec4(0, 0, 0, 0)


proc fitted(first, second, length: float32): float32 =
  if first + second <= length:
    return 1

  max(length, 0) / (first + second)


proc feathered*(area: ClipRect; radii, widths: Vec4): Feather =
  let vertical = fitted(widths[0], widths[2], area.size.y)
  let horizontal = fitted(widths[1], widths[3], area.size.x)
  Feather(area: area, radii: radii, widths: widths * vec4(vertical, horizontal, vertical, horizontal))


proc clear*(drawList: DrawList) =
  drawList.vertices.setLen(0)
  drawList.indices.setLen(0)
  drawList.commands.setLen(0)
  drawList.textureUpdates.setLen(0)
  drawList.strokes.setLen(0)
  drawList.pieces.setLen(0)
  drawList.layers.setLen(0)
  drawList.feather = Feather()


proc cover(drawList: DrawList; low, high: Vec2) =
  if drawList.layers.len == 0 or low.x >= high.x or low.y >= high.y:
    return

  let layer = addr drawList.layers[^1]
  layer.low = min(layer.low, low)
  layer.high = max(layer.high, high)


proc coverIndices(drawList: DrawList; offset, count: uint32) =
  if drawList.layers.len == 0:
    return

  var low = vec2(Inf, Inf)
  var high = vec2(-Inf, -Inf)

  for index in offset ..< offset + count:
    let position = drawList.vertices[drawList.indices[index]].position
    low = min(low, position)
    high = max(high, position)

  let clip = drawList.clip
  drawList.cover(max(low, clip.position), min(high, clip.position + clip.size))


proc blurReach*(deviation: float32): float32 =
  ceil(deviation * 4) + 2


proc farthest(offset: Vec2): float32 =
  ceil(max(abs(offset.x), abs(offset.y)))


proc reach(shadow: LayerShadow): float32 =
  if shadow.color.a <= 0:
    return

  shadow.deviation.blurReach + shadow.offset.farthest


proc effectReach*(effects: LayerEffects): float32 =
  result = max(effects.shadow.reach, effects.innerShadow.reach)

  if effects.deviation > 0:
    result += effects.deviation.blurReach


proc openLayer*(drawList: DrawList; effects: LayerEffects; matrix: Mat3; bounds: ClipRect) =
  drawList.layers.add OpenLayer(
    command: drawList.commands.len,
    low: vec2(Inf, Inf),
    high: vec2(-Inf, -Inf),
    reach: effects.effectReach
  )
  drawList.commands.add Command(
    kind: beginLayer,
    opacity: effects.opacity,
    matrix: matrix,
    bounds: bounds,
    deviation: effects.deviation,
    shadow: effects.shadow,
    innerShadow: effects.innerShadow,
    contentFeather: effects.feather
  )


proc composited(command: Command): ClipRect =
  let region = command.region
  let extent = command.matrix.extent(region.position, region.position + region.size)

  if not extent.bounded:
    return command.bounds

  ClipRect(position: extent.low, size: extent.high - extent.low).intersect(command.bounds)


proc backdropReach*(command: Command): float32 =
  command.deviation.blurReach + command.offset.farthest


proc grown*(clip: ClipRect; margin: float32): ClipRect =
  let spread = vec2(margin, margin)
  ClipRect(position: clip.position - spread, size: clip.size + spread * 2)


proc addBackdropBlur*(
  drawList: DrawList;
  box: ClipRect;
  radii: Vec4;
  deviation, opacity: float32;
  matrix: Mat3;
  bounds: ClipRect;
  offset = vec2(0, 0);
  mask = BackdropMask();
  feather = Feather()
) =
  let unchanged = deviation <= 0 and offset == vec2(0, 0)

  if unchanged or opacity <= 0 or box.isEmpty:
    return

  let command = Command(
    kind: backdropBlur,
    region: box,
    opacity: opacity,
    matrix: matrix,
    bounds: bounds,
    radii: radii,
    deviation: deviation,
    offset: offset,
    mask: mask,
    contentFeather: feather
  )
  let covered = command.composited

  if covered.isEmpty:
    return

  let reach = covered.grown(command.backdropReach)
  drawList.commands.add command
  drawList.cover(reach.position, reach.position + reach.size)


proc closeLayer*(drawList: DrawList) =
  let layer = drawList.layers.pop()

  if layer.low.x >= layer.high.x or drawList.commands[layer.command].opacity <= 0:
    drawList.commands.setLen(layer.command)
    return

  let command = addr drawList.commands[layer.command]
  let reach = layer.reach
  let identity = command.matrix.isIdentity and reach <= 0
  let pad = if command.matrix.isTranslation: vec2(reach, reach) else: vec2(reach + 1, reach + 1)
  let low = floor(layer.low) - pad
  let high = ceil(layer.high) + pad
  command.region = ClipRect(position: low, size: high - low)

  if identity:
    command.bounds = command.region

  let covered = command[].composited

  if covered.isEmpty:
    drawList.commands.setLen(layer.command)
    return

  drawList.commands.add Command(kind: endLayer)
  drawList.cover(covered.position, covered.position + covered.size)


proc withFeather(shader: ShaderKind): ShaderKind =
  case shader
  of boxShader: featheredBoxShader
  of shadowShader: featheredShadowShader
  of gradientShader: featheredGradientShader
  of dashedBorderShader: featheredDashedBorderShader
  else: shader


proc sharesFeather(drawList: DrawList; command: Command): bool =
  command.shader notin featheredShaders or command.feather == drawList.feather


proc addCommand(drawList: DrawList; indexOffset, indexCount, texture: uint32; plain = boxShader) =
  let shader = if drawList.feather.fades: plain.withFeather else: plain
  drawList.coverIndices(indexOffset, indexCount)

  if drawList.commands.len > 0:
    let last = addr drawList.commands[^1]
    let mergeable = last.kind == CommandKind.draw and last.texture == texture and
      last.shader == shader and last.clip == drawList.clip and drawList.sharesFeather(last[])

    if mergeable and last.indexOffset + last.indexCount == indexOffset:
      last.indexCount += indexCount
      return

  drawList.commands.add Command(
    kind: draw,
    indexOffset: indexOffset,
    indexCount: indexCount,
    texture: texture,
    shader: shader,
    clip: drawList.clip,
    feather: drawList.feather
  )


proc paintedArea(drawList: DrawList; first: int): ClipRect =
  var low = vec2(Inf, Inf)
  var high = vec2(-Inf, -Inf)

  for index in first ..< drawList.vertices.len:
    low = min(low, drawList.vertices[index].position)
    high = max(high, drawList.vertices[index].position)

  ClipRect(position: low, size: high - low).intersect(drawList.clip)


proc addGizmos*(
  drawList: DrawList;
  vertexOffset, indexOffset: int;
  area: ClipRect;
  depth: uint32;
  flipped: bool
) =
  let painted = drawList.paintedArea(vertexOffset)

  if drawList.indices.len == indexOffset or painted.isEmpty:
    return

  drawList.cover(painted.position, painted.position + painted.size)
  drawList.commands.add Command(
    kind: drawGizmos,
    indexOffset: indexOffset.uint32,
    indexCount: uint32(drawList.indices.len - indexOffset),
    texture: depth,
    clip: drawList.clip,
    vertexOffset: vertexOffset.uint32,
    vertexCount: uint32(drawList.vertices.len - vertexOffset),
    area: area,
    painted: painted,
    flipped: flipped
  )


proc area*(stroke: Stroke): ClipRect =
  var low = stroke.points[0]
  var high = stroke.points[0]

  for point in stroke.points:
    low = min(low, point)
    high = max(high, point)

  let slant = max(abs(stroke.startSlant), abs(stroke.finishSlant))
  ClipRect(position: low, size: high - low).grown((stroke.halfWidth + 1) * max(1 + slant, sqrt(2'f32)))


proc coverStrokes(drawList: DrawList; first: int) =
  if drawList.layers.len == 0:
    return

  for index in first ..< drawList.strokes.len:
    let area = drawList.strokes[index].area.intersect(drawList.clip)
    drawList.cover(area.position, area.position + area.size)


proc addStrokes*(drawList: DrawList; first: int; area = ClipRect(); depth = 0'u32; flipped = false) =
  let count = uint32(drawList.strokes.len - first)

  if count == 0:
    return

  drawList.coverStrokes(first)

  if drawList.commands.len > 0:
    let last = addr drawList.commands[^1]
    let mergeable = last.kind == drawStrokes and last.clip == drawList.clip and last.texture == depth and
      last.area == area and last.flipped == flipped

    if mergeable and last.strokeOffset + last.strokeCount == first.uint32:
      last.strokeCount += count
      return

  drawList.commands.add Command(
    kind: drawStrokes,
    strokeOffset: first.uint32,
    strokeCount: count,
    texture: depth,
    clip: drawList.clip,
    area: area,
    flipped: flipped
  )


proc featherStart(local: float32): float32 =
  if local <= edgeTolerance:
    return feather

  0


proc featherEnd(local, size, frame: float32): float32 =
  if local + size >= frame - edgeTolerance:
    return feather

  0


proc uvPerPixel(uv0, uv1, size: Vec2): Vec2 =
  vec2(
    if size.x > 0: (uv1.x - uv0.x) / size.x else: 0,
    if size.y > 0: (uv1.y - uv0.y) / size.y else: 0
  )


proc addShaded*(
  drawList: DrawList;
  position, size, uv0, uv1: Vec2;
  colors: array[4, Color];
  radii: Vec4;
  texture: uint32;
  local, frame: Vec2;
  tile = vec4(0, 0, 0, 0);
  border = 0'f32;
  shader = boxShader
) =
  let base = drawList.vertices.len.uint32
  let indexOffset = drawList.indices.len.uint32
  let low = vec2(featherStart(local.x), featherStart(local.y))
  let high = vec2(featherEnd(local.x, size.x, frame.x), featherEnd(local.y, size.y, frame.y))
  let rate = uvPerPixel(uv0, uv1, size)
  let start = position - low
  let extent = size + low + high
  let uvStart = uv0 - low * rate
  let uvEnd = uv1 + high * rate
  let localStart = local - low

  for index, corner in [vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)]:
    drawList.vertices.add Vertex(
      position: start + corner * extent,
      uv: mix(uvStart, uvEnd, corner),
      color: colors[index].rgba,
      local: localStart + corner * extent,
      size: frame,
      radii: radii,
      border: border,
      tile: tile
    )

  drawList.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]
  drawList.addCommand(indexOffset, 6, texture, shader)


proc addPiece*(
  drawList: DrawList;
  position, size, uv0, uv1: Vec2;
  color: Color;
  radii: Vec4;
  texture: uint32;
  local, frame: Vec2;
  tile = vec4(0, 0, 0, 0);
  border = 0'f32;
  shader = boxShader
) =
  let colors = [color, color, color, color]
  drawList.addShaded(position, size, uv0, uv1, colors, radii, texture, local, frame, tile, border, shader)


proc addQuad*(
  drawList: DrawList;
  position, size, uv0, uv1: Vec2;
  color: Color;
  radii: Vec4;
  texture: uint32;
  border = 0'f32
) =
  drawList.addPiece(position, size, uv0, uv1, color, radii, texture, vec2(0, 0), size, border = border)


proc channels(color: ColorRGBA): Vec4 =
  vec4(color.r.float32, color.g.float32, color.b.float32, color.a.float32) / 255


proc addCornerGradient*(drawList: DrawList; position, size: Vec2; colors: array[4, Color]; radii: Vec4) =
  if size.x <= 0 or size.y <= 0:
    return

  let base = drawList.vertices.len.uint32
  let indexOffset = drawList.indices.len.uint32
  let margin = vec2(feather, feather)
  let extent = size + margin * 2
  let twist = colors[0].rgba.channels - colors[1].rgba.channels + colors[2].rgba.channels - colors[3].rgba.channels

  for index, corner in [vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)]:
    drawList.vertices.add Vertex(
      position: position - margin + corner * extent,
      uv: corner,
      color: colors[index].rgba,
      local: corner * extent - margin,
      size: size,
      radii: radii,
      tile: twist
    )

  drawList.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]
  drawList.addCommand(indexOffset, 6, 0, gradientShader)


proc borderHole(position, size: Vec2; radii: Vec4; border: float32): tuple[low, high: Vec2] =
  let topRadius = max(radii.x, radii.y)
  let bottomRadius = max(radii.z, radii.w)
  let cornersMeet = max(topRadius, bottomRadius) * 2 > size.x

  if cornersMeet:
    return

  let top = max(border, topRadius) + borderFade
  let bottom = max(border, bottomRadius) + borderFade
  let side = border + borderFade
  result.low = ceil(position + vec2(side, top))
  result.high = floor(position + size - vec2(side, bottom))


proc addBorder*(
  drawList: DrawList;
  position, size, uv: Vec2;
  color: Color;
  radii: Vec4;
  texture: uint32;
  border: float32;
  dashLength, dashSpacing, dashRoundness = 0'f32
) =
  let dash = vec4(dashLength, dashSpacing, dashRoundness, 0)
  let shader = if dashSpacing > 0: dashedBorderShader else: boxShader
  let tile = if dashSpacing > 0: dash else: vec4(0, 0, 0, 0)
  let hole = borderHole(position, size, radii, border)
  let gap = hole.high - hole.low

  if gap.x < smallestHole or gap.y < smallestHole:
    drawList.addPiece(position, size, uv, uv, color, radii, texture, vec2(0, 0), size, tile, border, shader)
    return

  let far = position + size
  let strips = [
    (corner: position, size: vec2(size.x, hole.low.y - position.y)),
    (corner: vec2(position.x, hole.high.y), size: vec2(size.x, far.y - hole.high.y)),
    (corner: vec2(position.x, hole.low.y), size: vec2(hole.low.x - position.x, gap.y)),
    (corner: vec2(hole.high.x, hole.low.y), size: vec2(far.x - hole.high.x, gap.y))
  ]

  for strip in strips:
    let local = strip.corner - position
    drawList.addPiece(strip.corner, strip.size, uv, uv, color, radii, texture, local, size, tile, border, shader)


proc addShadowQuad(
  drawList: DrawList;
  position, size, offset, low, high: Vec2;
  blur: float32;
  color: Color;
  radii: Vec4;
  inner: float32
) =
  let base = drawList.vertices.len.uint32
  let indexOffset = drawList.indices.len.uint32

  for corner in [vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)]:
    let local = mix(low, high, corner)
    drawList.vertices.add Vertex(
      position: position + offset + local,
      color: color.rgba,
      local: local,
      size: size,
      radii: radii,
      border: blur,
      tile: vec4(offset.x, offset.y, inner, 0)
    )

  drawList.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]
  drawList.addCommand(indexOffset, 6, 0, shadowShader)


proc addBoxShadow*(drawList: DrawList; position, size, offset: Vec2; blur: float32; color: Color; radii: Vec4) =
  let reach = max(blur, 1) * 1.5'f32 + feather
  let margin = vec2(reach, reach)
  drawList.addShadowQuad(position, size, offset, -margin, size + margin, blur, color, radii, 0)


proc addInnerBoxShadow*(drawList: DrawList; position, size, offset: Vec2; blur: float32; color: Color; radii: Vec4) =
  let margin = vec2(feather, feather)
  drawList.addShadowQuad(position, size, offset, -offset - margin, size - offset + margin, blur, color, radii, 1)


proc addGlyph*(drawList: DrawList; position, size, uv0, uv1: Vec2; color: Color; texture: uint32) =
  let base = drawList.vertices.len.uint32
  let indexOffset = drawList.indices.len.uint32
  let rgba = color.rgba
  let far = position + size
  drawList.vertices.add Vertex(position: position, uv: uv0, color: rgba, size: size, border: -1)
  drawList.vertices.add Vertex(
    position: vec2(far.x, position.y),
    uv: vec2(uv1.x, uv0.y),
    color: rgba,
    local: vec2(size.x, 0),
    size: size,
    border: -1
  )
  drawList.vertices.add Vertex(position: far, uv: uv1, color: rgba, local: size, size: size, border: -1)
  drawList.vertices.add Vertex(
    position: vec2(position.x, far.y),
    uv: vec2(uv0.x, uv1.y),
    color: rgba,
    local: vec2(0, size.y),
    size: size,
    border: -1
  )
  drawList.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]
  drawList.addCommand(indexOffset, 6, texture)


proc addPieces(drawList: DrawList; pieces: openArray[CurvePiece]; scale: float32) =
  for piece in pieces:
    let start = piece.start * scale
    let control = piece.control * scale
    let finish = piece.finish * scale
    let straight = if piece.straight: 1'f32 else: 0'f32
    drawList.pieces.add vec4(start.x, start.y, control.x, control.y)
    drawList.pieces.add vec4(finish.x, finish.y, straight, 0)


proc piecesBounds(pieces: openArray[CurvePiece]): CurveBox =
  result.low = pieces[0].start
  result.high = pieces[0].start

  for piece in pieces:
    for point in [piece.start, piece.control, piece.finish]:
      result.low = min(result.low, point)
      result.high = max(result.high, point)


proc pieceBoxes(pieces: openArray[CurvePiece]; scale, reach: float32): seq[CurveBox] =
  let padding = vec2(reach, reach)

  for piece in pieces:
    let bounds = [piece].piecesBounds
    result.add (bounds.low * scale - padding, bounds.high * scale + padding)


proc joined(boxes: openArray[CurveBox]): CurveBox =
  result = boxes[0]

  for box in boxes:
    result.low = min(result.low, box.low)
    result.high = max(result.high, box.high)


proc cover(strip: var CurveStrip; box: CurveBox; index: int) =
  if strip.count == 0:
    strip = CurveStrip(box: box, first: index)

  strip.count = index - strip.first + 1
  strip.box = [strip.box, box].joined


proc curveStrip(boxes: openArray[CurveBox]; axis: int; start, finish: float32): CurveStrip =
  for index, box in boxes:
    if box.high[axis] > start and box.low[axis] < finish:
      result.cover(box, index)

  result.box.low[axis] = start
  result.box.high[axis] = finish


proc curveStrips(boxes: openArray[CurveBox]; splits: bool): seq[CurveStrip] =
  let whole = boxes.joined
  let size = whole.high - whole.low
  let axis = if size.x >= size.y: 0 else: 1
  let start = floor(whole.low[axis])
  let length = max(ceil(size[axis] / curveStripLimit), curveStripLength)
  let count = clamp(ceil((whole.high[axis] - start) / length).int, 1, curveStripLimit + 1)

  if not splits or boxes.len == 1 or count == 1:
    return @[CurveStrip(box: whole, count: boxes.len)]

  for index in 0 ..< count:
    let low = start + index.float32 * length
    let strip = boxes.curveStrip(axis, low, low + length)

    if strip.count > 0:
      result.add strip


proc addCurveQuad(
  drawList: DrawList;
  box: CurveBox;
  color: Color;
  parameters, tangents: Vec4;
  roundness: float32
) =
  let base = drawList.vertices.len.uint32
  let indexOffset = drawList.indices.len.uint32

  for corner in [vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)]:
    let position = mix(box.low, box.high, corner)
    drawList.vertices.add Vertex(
      position: position,
      color: color.rgba,
      local: position,
      size: box.high - box.low,
      radii: parameters,
      border: roundness,
      tile: tangents
    )

  drawList.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]
  drawList.addCommand(indexOffset, 6, 0, curveShader)


proc addCurve*(
  drawList: DrawList;
  pieces: openArray[CurvePiece];
  color: Color;
  width, scale: float32;
  roundness = -1'f32;
  startTangent, finishTangent = vec2(0, 0)
) =
  if pieces.len == 0:
    return

  let pixelWidth = width * scale
  let halfWidth = max(pixelWidth, 1) * 0.5
  let fade = min(pixelWidth, 1)
  let first = drawList.pieces.len div 2
  drawList.addPieces(pieces, scale)
  let reach = if roundness < 0: halfWidth else: halfWidth * 1.5'f32
  let boxes = pieces.pieceBoxes(scale, reach + 1)
  let tangents = vec4(startTangent.x, startTangent.y, finishTangent.x, finishTangent.y)

  for strip in boxes.curveStrips(splits = roundness < 0):
    let parameters = vec4(float32(first + strip.first), strip.count.float32, halfWidth, fade)
    drawList.addCurveQuad(strip.box, color, parameters, tangents, roundness)


{.pop.}
