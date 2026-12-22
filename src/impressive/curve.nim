{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/math
import vmath
import drawlist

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

  DashRun* = object
    pieces*: seq[CurvePiece]
    startTangent*: Vec2
    finishTangent*: Vec2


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


proc cubicSection(start, first, second, finish: Vec2; low, high: float32): array[4, Vec2] =
  let span = high - low
  let sectionStart = cubicPoint(start, first, second, finish, low)
  let sectionFinish = cubicPoint(start, first, second, finish, high)
  let startTangent = (first - start) * (1 - low) * (1 - low) +
    (second - first) * (2 * (1 - low) * low) +
    (finish - second) * (low * low)
  let finishTangent = (first - start) * (1 - high) * (1 - high) +
    (second - first) * (2 * (1 - high) * high) +
    (finish - second) * (high * high)
  [sectionStart, sectionStart + startTangent * span, sectionFinish - finishTangent * span, sectionFinish]


proc cubicPieces(start, first, second, finish: Vec2; tolerance: float32): seq[CurvePiece] =
  let count = cubicSplitCount(start, first, second, finish, tolerance)

  for index in 0 ..< count:
    let section = cubicSection(start, first, second, finish, index / count, (index + 1) / count)
    let control = (section[1] * 3 + section[2] * 3 - section[0] - section[3]) * 0.25
    result.add quadraticPiece(section[0], control, section[3], tolerance)


proc spanPieces*(start, after, before, finish: Vec2; hasAfter, hasBefore: bool; tolerance: float32): seq[CurvePiece] =
  if hasAfter and hasBefore:
    return cubicPieces(start, after, before, finish, tolerance)

  if hasAfter:
    return @[quadraticPiece(start, after, finish, tolerance)]

  if hasBefore:
    return @[quadraticPiece(start, before, finish, tolerance)]

  @[segmentPiece(start, finish)]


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
  lengthSections = 8
  newtonSteps = 8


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


proc arcLength(piece: CurvePiece; low, high: float32): float32 =
  let step = (high - low) / lengthSections

  for index in 0 ..< lengthSections:
    let sectionLow = low + step * index.float32
    result += piece.gaussLength(sectionLow, sectionLow + step)


proc parameterAt(piece: CurvePiece; distance, total: float32): float32 =
  if total <= 0:
    return 0

  result = clamp(distance / total, 0, 1)

  for step in 0 ..< newtonSteps:
    let speed = length(piece.derivativeAt(result))

    if speed < 1e-6:
      return result

    result = clamp(result - (piece.arcLength(0, result) - distance) / speed, 0, 1)


proc section(piece: CurvePiece; low, high: float32): CurvePiece =
  let start = piece.pointAt(low)
  let finish = piece.pointAt(high)
  let control = start + piece.derivativeAt(low) * ((high - low) * 0.5)
  CurvePiece(start: start, control: control, finish: finish, straight: piece.straight)


proc cumulativeLengths(pieces: openArray[CurvePiece]): seq[float32] =
  result = @[0'f32]

  for piece in pieces:
    result.add result[^1] + piece.arcLength(0, 1)


proc addSection(run: var DashRun; piece: CurvePiece; pieceStart, pieceLength, low, high: float32) =
  let pieceEnd = pieceStart + pieceLength

  if high < pieceStart or low > pieceEnd:
    return

  let first = piece.parameterAt(max(low, pieceStart) - pieceStart, pieceLength)
  let last = piece.parameterAt(min(high, pieceEnd) - pieceStart, pieceLength)

  if run.pieces.len == 0:
    run.startTangent = piece.tangentAt(first)

  run.pieces.add piece.section(first, last)
  run.finishTangent = piece.tangentAt(last)


proc dashRun(pieces: openArray[CurvePiece]; cumulative: openArray[float32]; low, high: float32): DashRun =
  for index, piece in pieces:
    result.addSection(piece, cumulative[index], cumulative[index + 1] - cumulative[index], low, high)


proc dashRuns*(pieces: openArray[CurvePiece]; length, spacing: float32): seq[DashRun] =
  let period = length + spacing

  if pieces.len == 0 or spacing <= 0 or period <= 0:
    return

  let cumulative = pieces.cumulativeLengths
  let total = cumulative[^1]
  var low = 0'f32

  while low <= total:
    result.add pieces.dashRun(cumulative, low, min(low + length, total))
    low += period


{.pop.}
