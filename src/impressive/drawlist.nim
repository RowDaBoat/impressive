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

  Command* = object
    kind*: CommandKind
    indexOffset*: uint32
    indexCount*: uint32
    texture*: uint32
    clip*: ClipRect

  TextureFormat* = enum
    alpha, rgba

  TextureUpdate* = object
    texture*: uint32
    format*: TextureFormat
    width*, height*: int
    pixels*: ptr UncheckedArray[uint8]

  DrawList* = ref object
    vertices*: seq[Vertex]
    indices*: seq[uint32]
    commands*: seq[Command]
    textureUpdates*: seq[TextureUpdate]
    clip*: ClipRect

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

proc addCommand(drawList: DrawList; indexOffset, indexCount, texture: uint32) =
  if drawList.commands.len > 0:
    let last = addr drawList.commands[^1]
    if last.kind == draw and last.texture == texture and last.clip == drawList.clip and last.indexOffset + last.indexCount == indexOffset:
      last.indexCount += indexCount
      return
  drawList.commands.add Command(kind: draw, indexOffset: indexOffset, indexCount: indexCount, texture: texture, clip: drawList.clip)

proc addPiece*(drawList: DrawList; position, size, uv0, uv1: Vec2; color: Color; radii: Vec4; texture: uint32; local, frame: Vec2; tile = vec4(0, 0, 0, 0); border = 0'f32) =
  let base = drawList.vertices.len.uint32
  let indexOffset = drawList.indices.len.uint32
  for corner in [vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)]:
    drawList.vertices.add Vertex(
      position: position + corner * size,
      uv: mix(uv0, uv1, corner),
      color: color.rgba,
      local: local + corner * size,
      size: frame,
      radii: radii,
      border: border,
      tile: tile
    )
  drawList.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]
  drawList.addCommand(indexOffset, 6, texture)

proc addQuad*(drawList: DrawList; position, size, uv0, uv1: Vec2; color: Color; radii: Vec4; texture: uint32; border = 0'f32) =
  drawList.addPiece(position, size, uv0, uv1, color, radii, texture, vec2(0, 0), size, border = border)
