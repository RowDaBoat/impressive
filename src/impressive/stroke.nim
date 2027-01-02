{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/math
import vmath
import chroma
import curve
import drawlist

type
  Span* = object
    points*: array[4, Vec2]
    depths*: Vec2
    curved*: bool

  Brush* = object
    color*: ColorRGBA
    halfWidth*: float32
    roundness*: float32
    behind*: float32
    fade*: float32

const
  strokeFlatness = 0.1'f32
  strokeFringe = 1'f32
  sectionLimit = 128
  bisectionLimit = 8
  sharpestBend = 1.6'f32
  gentleBend = 0.95'f32
  sharpestJoint = 0.9'f32
  shortestSpan = 1e-3'f32
  dotLength = 0.01'f32
  roundJoint = 1'f32


proc brush*(color: Color; width: float32; roundness, behind = 1'f32): Brush =
  Brush(
    color: color.rgba,
    halfWidth: max(width, 1) * 0.5,
    roundness: roundness,
    behind: behind,
    fade: min(width, 1)
  )


proc straightSpan*(start, finish: Vec2; depths = vec2(0, 0)): Span =
  let third = (finish - start) / 3
  Span(points: [start, start + third, finish - third, finish], depths: depths)


proc curvedSpan*(points: array[4, Vec2]; scale: float32): Span =
  result.curved = true

  for index, point in points:
    result.points[index] = point * scale


proc dotSpan*(point, direction: Vec2): Span =
  straightSpan(point - direction * dotLength, point + direction * dotLength)


proc isShort*(span: Span): bool =
  for point in span.points:
    if length(point - span.points[0]) > shortestSpan:
      return false

  true


proc directionFrom(points: array[4, Vec2]): Vec2 =
  for index in 1 .. 3:
    let along = points[index] - points[0]

    if length(along) > shortestSpan:
      return normalize(along)

  vec2(1, 0)


proc directionTo(points: array[4, Vec2]): Vec2 =
  for index in countdown(2, 0):
    let along = points[3] - points[index]

    if length(along) > shortestSpan:
      return normalize(along)

  vec2(1, 0)


proc addStroke(drawList: DrawList; points: array[4, Vec2]; depths: Vec2; brush: Brush) =
  var placed = points

  if length(points[1] - points[0]) <= shortestSpan:
    placed[1] = points[0] + points.directionFrom * shortestSpan

  if length(points[3] - points[2]) <= shortestSpan:
    placed[2] = points[3] - points.directionTo * shortestSpan

  drawList.strokes.add Stroke(
    points: placed,
    startCap: noCap,
    finishCap: noCap,
    halfWidth: brush.halfWidth,
    behind: brush.behind,
    fade: brush.fade,
    color: brush.color,
    depths: depths
  )


proc isGentle(before, after: Vec2): bool =
  dot(before, after) >= gentleBend * length(before) * length(after)


proc angleBetween(before, after: Vec2): float32 =
  if min(length(before), length(after)) <= shortestSpan:
    return 0

  arctan2(abs(before.x * after.y - before.y * after.x), dot(before, after))


proc bend(points: array[4, Vec2]): float32 =
  let first = points[1] - points[0]
  let middle = points[2] - points[1]
  let last = points[3] - points[2]

  if isGentle(first, middle) and isGentle(middle, last):
    return 0

  if length(middle) <= shortestSpan:
    return angleBetween(first, last)

  angleBetween(first, middle) + angleBetween(middle, last)


proc addBends(drawList: DrawList; points: array[4, Vec2]; brush: Brush; limit: float32; level = 0) =
  if points.bend <= limit:
    drawList.addStroke(points, vec2(0, 0), brush)
    return

  if level == bisectionLimit:
    drawList.addStroke(straightSpan(points[0], points[3]).points, vec2(0, 0), brush)
    return

  drawList.addBends(points.cubicSection(0, 0.5), brush, limit, level + 1)
  drawList.addBends(points.cubicSection(0.5, 1), brush, limit, level + 1)


proc sectionCount(points: array[4, Vec2]): int =
  let first = length(points[0] - points[1] * 2 + points[2])
  let last = length(points[1] - points[2] * 2 + points[3])
  clamp(ceil(sqrt(max(first, last) * 0.75 / strokeFlatness) / strokeSteps).int, 1, sectionLimit)


proc addCurve(drawList: DrawList; points: array[4, Vec2]; brush: Brush) =
  let count = points.sectionCount
  let limit = min(3 * sqrt(8 * strokeFlatness / brush.halfWidth), sharpestBend)

  if count == 1:
    drawList.addBends(points, brush, limit)
    return

  for index in 0 ..< count:
    drawList.addBends(points.cubicSection(index / count, (index + 1) / count), brush, limit)


proc join(before, after: var Stroke) =
  let incoming = before.points.directionTo
  let outgoing = after.points.directionFrom
  let alignment = dot(incoming, outgoing)
  let slant = (incoming.x * outgoing.y - incoming.y * outgoing.x) / (1 + max(alignment, 0))
  let overhang = abs(slant) * (before.halfWidth + strokeFringe)
  let room = min(length(before.points[3] - before.points[0]), length(after.points[3] - after.points[0]))

  if alignment < sharpestJoint or overhang > room:
    before.finishCap = roundJoint
    return

  before.finishSlant = -slant
  after.startSlant = slant


proc addRun*(drawList: DrawList; spans: openArray[Span]; brush: Brush; closed = false) =
  let first = drawList.strokes.len

  for span in spans:
    if span.curved:
      drawList.addCurve(span.points, brush)
    else:
      drawList.addStroke(span.points, span.depths, brush)

  let last = drawList.strokes.high

  if last < first:
    return

  for index in first ..< last:
    join(drawList.strokes[index], drawList.strokes[index + 1])

  if closed:
    join(drawList.strokes[last], drawList.strokes[first])
    return

  drawList.strokes[first].startCap = brush.roundness
  drawList.strokes[last].finishCap = brush.roundness


proc curveSpan(span: ResolvedSpan; scale: float32): Span =
  if span.hasAfter and span.hasBefore:
    return curvedSpan([span.start, span.after, span.before, span.finish], scale)

  if span.hasAfter or span.hasBefore:
    let control = if span.hasAfter: span.after else: span.before
    return curvedSpan(raised(span.start, control, span.finish), scale)

  straightSpan(span.start * scale, span.finish * scale)


proc pieceSpan(piece: CurvePiece; scale: float32): Span =
  if piece.straight:
    return straightSpan(piece.start * scale, piece.finish * scale)

  curvedSpan(raised(piece.start, piece.control, piece.finish), scale)


proc addSpans(drawList: DrawList; spans: seq[Span]; brush: Brush; point, direction: Vec2) =
  var visible: seq[Span]

  for span in spans:
    if not span.isShort:
      visible.add span

  if visible.len == 0:
    visible.add dotSpan(point, direction)

  drawList.addRun(visible, brush)


proc addLine*(drawList: DrawList; line: openArray[ResolvedSpan]; brush: Brush; scale: float32) =
  if line.len == 0:
    return

  let first = drawList.strokes.len
  var spans: seq[Span]

  for span in line:
    spans.add span.curveSpan(scale)

  drawList.addSpans(spans, brush, line[0].start * scale, vec2(1, 0))
  drawList.addStrokes(first)


proc addDashes*(drawList: DrawList; runs: openArray[DashRun]; brush: Brush; scale: float32) =
  let first = drawList.strokes.len

  for run in runs:
    var spans: seq[Span]

    for piece in run.pieces:
      spans.add piece.pieceSpan(scale)

    drawList.addSpans(spans, brush, run.pieces[0].start * scale, run.startTangent)

  drawList.addStrokes(first)


{.pop.}
