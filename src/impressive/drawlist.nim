import vmath
import chroma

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

  CommandKind* = enum
    draw

  ShaderKind* = enum
    boxShader, curveShader

  CurvePiece* = object
    start*, control*, finish*: Vec2
    straight*: bool

  Command* = object
    kind*: CommandKind
    indexOffset*: uint32
    indexCount*: uint32
    texture*: uint32
    shader*: ShaderKind
    clip*: ClipRect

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
    handle*: uint64
    region*: TextureRegion

  DrawList* = ref object
    vertices*: seq[Vertex]
    indices*: seq[uint32]
    commands*: seq[Command]
    textureUpdates*: seq[TextureUpdate]
    pieces*: seq[Vec4]
    clip*: ClipRect

const
  feather = 1'f32
  edgeTolerance = 0.01'f32


proc intersect*(a, b: ClipRect): ClipRect =
  let low = max(a.position, b.position)
  let high = min(a.position + a.size, b.position + b.size)
  ClipRect(position: low, size: max(high - low, vec2(0, 0)))


proc isEmpty*(clip: ClipRect): bool =
  clip.size.x <= 0 or clip.size.y <= 0


proc clear*(drawList: DrawList) =
  drawList.vertices.setLen(0)
  drawList.indices.setLen(0)
  drawList.commands.setLen(0)
  drawList.textureUpdates.setLen(0)
  drawList.pieces.setLen(0)


proc addCommand(drawList: DrawList; indexOffset, indexCount, texture: uint32; shader = boxShader) =
  if drawList.commands.len > 0:
    let last = addr drawList.commands[^1]
    let mergeable = last.kind == draw and last.texture == texture and
      last.shader == shader and last.clip == drawList.clip

    if mergeable and last.indexOffset + last.indexCount == indexOffset:
      last.indexCount += indexCount
      return

  drawList.commands.add Command(
    kind: draw,
    indexOffset: indexOffset,
    indexCount: indexCount,
    texture: texture,
    shader: shader,
    clip: drawList.clip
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
  border = 0'f32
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
  drawList.addCommand(indexOffset, 6, texture)


proc addPiece*(
  drawList: DrawList;
  position, size, uv0, uv1: Vec2;
  color: Color;
  radii: Vec4;
  texture: uint32;
  local, frame: Vec2;
  tile = vec4(0, 0, 0, 0);
  border = 0'f32
) =
  drawList.addShaded(position, size, uv0, uv1, [color, color, color, color], radii, texture, local, frame, tile, border)


proc addQuad*(
  drawList: DrawList;
  position, size, uv0, uv1: Vec2;
  color: Color;
  radii: Vec4;
  texture: uint32;
  border = 0'f32
) =
  drawList.addPiece(position, size, uv0, uv1, color, radii, texture, vec2(0, 0), size, border = border)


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


proc piecesBounds(pieces: openArray[CurvePiece]): tuple[low, high: Vec2] =
  result.low = pieces[0].start
  result.high = pieces[0].start

  for piece in pieces:
    for point in [piece.start, piece.control, piece.finish]:
      result.low = min(result.low, point)
      result.high = max(result.high, point)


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
  let first = (drawList.pieces.len div 2).float32
  drawList.addPieces(pieces, scale)
  let bounds = pieces.piecesBounds
  let reach = if roundness < 0: halfWidth else: halfWidth * 1.5'f32
  let padding = vec2(reach + 1, reach + 1)
  let low = bounds.low * scale - padding
  let high = bounds.high * scale + padding
  let base = drawList.vertices.len.uint32
  let indexOffset = drawList.indices.len.uint32
  let parameters = vec4(first, pieces.len.float32, halfWidth, fade)
  let tangents = vec4(startTangent.x, startTangent.y, finishTangent.x, finishTangent.y)

  for corner in [vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)]:
    let position = mix(low, high, corner)
    drawList.vertices.add Vertex(
      position: position,
      color: color.rgba,
      local: position,
      size: high - low,
      radii: parameters,
      border: roundness,
      tile: tangents
    )

  drawList.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]
  drawList.addCommand(indexOffset, 6, 0, curveShader)
