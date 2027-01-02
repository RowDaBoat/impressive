{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/math
import vmath

const
  lengthSections = 8

type
  AnchorKind* = enum
    noAnchor, boxAnchor, parentAnchor, pointAnchor

  Anchor* = object
    kind*: AnchorKind
    target*: Hash
    fraction*: Vec2
    offset*: Vec2

  Knot* = object
    point*: Anchor
    before*: Anchor
    after*: Anchor

  CurvePiece* = object
    start*, control*, finish*: Vec2
    straight*: bool

  ResolvedSpan* = object
    start*, after*, before*, finish*: Vec2
    hasAfter*, hasBefore*: bool

  DashRun* = object
    pieces*: seq[CurvePiece]
    startTangent*: Vec2
    finishTangent*: Vec2

  PieceLengths = array[lengthSections + 1, float32]

  MeasuredPiece = object
    piece: CurvePiece
    lengths: PieceLengths
    start: float32


proc anchor*(fraction: Vec2; offset = vec2(0, 0)): Anchor =
  Anchor(kind: parentAnchor, fraction: fraction, offset: offset)


proc knot*(point: Anchor; before = Anchor(); after = Anchor()): Knot =
  Knot(point: point, before: before, after: after)


proc segmentPiece(start, finish: Vec2): CurvePiece =
  CurvePiece(start: start, control: (start + finish) * 0.5, finish: finish, straight: true)


proc quadraticPiece(start, control, finish: Vec2; tolerance: float32): CurvePiece =
  let deviation = length(start - control * 2 + finish) * 0.25
  let straight = deviation < tolerance
  CurvePiece(start: start, control: control, finish: finish, straight: straight)


proc cubicPoint(start, first, second, finish: Vec2; t: float32): Vec2 =
  let inverse = 1 - t
  start * (inverse * inverse * inverse) + first * (3 * inverse * inverse * t) +
    second * (3 * inverse * t * t) + finish * (t * t * t)


proc cubicSplitCount(start, first, second, finish: Vec2; tolerance: float32): int =
  let error = length(finish - second * 3 + first * 3 - start) * sqrt(3'f32) / 36
  max(1, ceil(cbrt(error / tolerance)).int)


proc cubicSection*(points: array[4, Vec2]; low, high: float32): array[4, Vec2] =
  let span = high - low
  let sectionStart = cubicPoint(points[0], points[1], points[2], points[3], low)
  let sectionFinish = cubicPoint(points[0], points[1], points[2], points[3], high)
  let startTangent = (points[1] - points[0]) * (1 - low) * (1 - low) +
    (points[2] - points[1]) * (2 * (1 - low) * low) +
    (points[3] - points[2]) * (low * low)
  let finishTangent = (points[1] - points[0]) * (1 - high) * (1 - high) +
    (points[2] - points[1]) * (2 * (1 - high) * high) +
    (points[3] - points[2]) * (high * high)
  [sectionStart, sectionStart + startTangent * span, sectionFinish - finishTangent * span, sectionFinish]


proc cubicPieces(start, first, second, finish: Vec2; tolerance: float32): seq[CurvePiece] =
  let count = cubicSplitCount(start, first, second, finish, tolerance)

  for index in 0 ..< count:
    let section = [start, first, second, finish].cubicSection(index / count, (index + 1) / count)
    let control = (section[1] * 3 + section[2] * 3 - section[0] - section[3]) * 0.25
    result.add quadraticPiece(section[0], control, section[3], tolerance)


proc pieces*(span: ResolvedSpan; tolerance: float32): seq[CurvePiece] =
  if span.hasAfter and span.hasBefore:
    return cubicPieces(span.start, span.after, span.before, span.finish, tolerance)

  if span.hasAfter:
    return @[quadraticPiece(span.start, span.after, span.finish, tolerance)]

  if span.hasBefore:
    return @[quadraticPiece(span.start, span.before, span.finish, tolerance)]

  @[segmentPiece(span.start, span.finish)]


proc raised*(start, control, finish: Vec2): array[4, Vec2] =
  [start, start + (control - start) * (2 / 3), finish + (control - finish) * (2 / 3), finish]


proc segmentDistance(point, start, finish: DVec2): float64 =
  let direction = finish - start
  let lengthSquared = dot(direction, direction)

  if lengthSquared == 0:
    return length(point - start)

  let t = clamp(dot(point - start, direction) / lengthSquared, 0.0, 1.0)
  length(point - (start + direction * t))


proc quadraticDistanceSquared(delta, linear, curvature: DVec2; t: float64): float64 =
  let offset = delta + (linear + curvature * t) * t
  dot(offset, offset)


proc quadraticDistance(point, start, control, finish: DVec2): float64 =
  let a = control - start
  let b = start - control * 2.0 + finish
  let c = a * 2.0
  let d = start - point
  let kk = 1.0 / dot(b, b)
  let kx = kk * dot(a, b)
  let ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0
  let kz = kk * dot(d, a)
  let p = ky - kx * kx
  let q = kx * (2.0 * kx * kx - 3.0 * ky) + kz
  let h = q * q + 4.0 * p * p * p

  if h >= 0:
    let root = sqrt(h)
    let t = clamp(cbrt((root - q) * 0.5) + cbrt((-root - q) * 0.5) - kx, 0.0, 1.0)
    return sqrt(quadraticDistanceSquared(d, c, b, t))

  let z = sqrt(-p)
  let v = arccos(q / (p * z * 2.0)) / 3.0
  let m = cos(v)
  let n = sin(v) * sqrt(3.0)
  let first = clamp((m + m) * z - kx, 0.0, 1.0)
  let second = clamp((-n - m) * z - kx, 0.0, 1.0)
  sqrt(min(quadraticDistanceSquared(d, c, b, first), quadraticDistanceSquared(d, c, b, second)))


proc distance*(piece: CurvePiece; point: Vec2): float32 =
  let target = dvec2(point.x, point.y)
  let start = dvec2(piece.start.x, piece.start.y)
  let control = dvec2(piece.control.x, piece.control.y)
  let finish = dvec2(piece.finish.x, piece.finish.y)

  if piece.straight:
    return segmentDistance(target, start, finish).float32

  quadraticDistance(target, start, control, finish).float32


proc distance*(pieces: openArray[CurvePiece]; point: Vec2): float32 =
  result = Inf

  for piece in pieces:
    result = min(result, piece.distance(point))


const
  gaussNodes = [-0.9061798459'f32, -0.5384693101, 0, 0.5384693101, 0.9061798459]
  gaussWeights = [0.2369268851'f32, 0.4786286705, 0.5688888889, 0.4786286705, 0.2369268851]
  newtonSteps = 8
  closeEnough = 0.01'f32


proc pointAt(piece: CurvePiece; t: float32): Vec2 =
  let inverse = 1 - t
  piece.start * (inverse * inverse) + piece.control * (2 * inverse * t) + piece.finish * (t * t)


proc derivativeAt(piece: CurvePiece; t: float32): Vec2 =
  (piece.control - piece.start) * (2 * (1 - t)) + (piece.finish - piece.control) * (2 * t)


proc tangentAt(piece: CurvePiece; t: float32): Vec2 =
  let derivative = piece.derivativeAt(t)

  if length(derivative) > 1e-6:
    return normalize(derivative)

  let chord = piece.finish - piece.start

  if length(chord) > 1e-6:
    return normalize(chord)

  vec2(1, 0)


proc gaussLength(piece: CurvePiece; low, high: float32): float32 =
  let half = (high - low) * 0.5
  let middle = (high + low) * 0.5

  for index, node in gaussNodes:
    result += gaussWeights[index] * length(piece.derivativeAt(middle + half * node))

  result * half


proc measured(piece: CurvePiece): PieceLengths =
  for index in 0 ..< lengthSections:
    let low = index.float32 / lengthSections
    result[index + 1] = result[index] + piece.gaussLength(low, low + 1 / lengthSections)


proc sectionAt(lengths: PieceLengths; distance: float32): int =
  while result < lengthSections - 1 and lengths[result + 1] < distance:
    inc result


proc parameterAt(piece: CurvePiece; lengths: PieceLengths; distance: float32): float32 =
  let index = lengths.sectionAt(distance)
  let span = lengths[index + 1] - lengths[index]
  let low = index.float32 / lengthSections
  let high = low + 1 / lengthSections

  if span <= 0:
    return low

  result = clamp(low + (distance - lengths[index]) / span / lengthSections, low, high)

  for step in 0 ..< newtonSteps:
    let speed = length(piece.derivativeAt(result))
    let error = lengths[index] + piece.gaussLength(low, result) - distance

    if speed < 1e-6 or abs(error) < closeEnough:
      return result

    result = clamp(result - error / speed, low, high)


proc section(piece: CurvePiece; low, high: float32): CurvePiece =
  let start = piece.pointAt(low)
  let finish = piece.pointAt(high)
  let control = start + piece.derivativeAt(low) * ((high - low) * 0.5)
  CurvePiece(start: start, control: control, finish: finish, straight: piece.straight)


proc measured(pieces: openArray[CurvePiece]): seq[MeasuredPiece] =
  var start = 0'f32

  for piece in pieces:
    let lengths = piece.measured
    result.add MeasuredPiece(piece: piece, lengths: lengths, start: start)
    start += lengths[lengthSections]


proc finish(measured: MeasuredPiece): float32 =
  measured.start + measured.lengths[lengthSections]


proc addSection(run: var DashRun; measured: MeasuredPiece; low, high: float32) =
  let piece = measured.piece
  let first = piece.parameterAt(measured.lengths, max(low, measured.start) - measured.start)
  let last = piece.parameterAt(measured.lengths, min(high, measured.finish) - measured.start)

  if run.pieces.len == 0:
    run.startTangent = piece.tangentAt(first)

  run.pieces.add piece.section(first, last)
  run.finishTangent = piece.tangentAt(last)


proc dashRun(pieces: seq[MeasuredPiece]; first: int; low, high: float32): DashRun =
  var index = first

  while index < pieces.len and pieces[index].start <= high:
    result.addSection(pieces[index], low, high)
    inc index


proc dashRuns*(pieces: openArray[CurvePiece]; length, spacing: float32): seq[DashRun] =
  let period = length + spacing

  if pieces.len == 0 or spacing <= 0 or period <= 0:
    return

  let measured = pieces.measured
  let total = measured[^1].finish
  var low = 0'f32
  var first = 0

  while low <= total:
    while measured[first].finish < low:
      inc first

    result.add measured.dashRun(first, low, min(low + length, total))
    low += period


{.pop.}
