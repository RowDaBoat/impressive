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

  CommandKind* = enum
    draw

  Command* = object
    kind*: CommandKind
    indexOffset*: uint32
    indexCount*: uint32
    texture*: uint32

  DrawList* = ref object
    vertices*: seq[Vertex]
    indices*: seq[uint32]
    commands*: seq[Command]

proc clear*(drawList: DrawList) =
  drawList.vertices.setLen(0)
  drawList.indices.setLen(0)
  drawList.commands.setLen(0)

proc addCommand(drawList: DrawList; indexOffset, indexCount: uint32) =
  if drawList.commands.len > 0:
    let last = addr drawList.commands[^1]
    if last.kind == draw and last.texture == 0 and last.indexOffset + last.indexCount == indexOffset:
      last.indexCount += indexCount
      return
  drawList.commands.add Command(kind: draw, indexOffset: indexOffset, indexCount: indexCount)

proc addBox*(drawList: DrawList; position, size: Vec2; color: Color; radii: Vec4) =
  let base = drawList.vertices.len.uint32
  let indexOffset = drawList.indices.len.uint32
  for corner in [vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)]:
    drawList.vertices.add Vertex(
      position: position + corner * size,
      uv: corner,
      color: color.rgba,
      local: corner * size,
      size: size,
      radii: radii
    )
  drawList.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]
  drawList.addCommand(indexOffset, 6)
