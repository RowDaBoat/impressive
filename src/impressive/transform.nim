{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import vmath

const
  linearTolerance = 1e-6'f32
  shiftTolerance = 1e-3'f32
  smallestDeterminant = 1e-9'f32
  smallestDepth = 1e-4'f32

type
  Extent* = object
    bounded*: bool
    low*, high*: Vec2


proc flattened*(matrix: Mat4): Mat3 =
  mat3(
    matrix[0, 0], matrix[0, 1], matrix[0, 3],
    matrix[1, 0], matrix[1, 1], matrix[1, 3],
    matrix[3, 0], matrix[3, 1], matrix[3, 3]
  )


proc perspective*(distance: float32): Mat4 =
  result = mat4()

  if distance > 0:
    result[2, 3] = -1 / distance


proc around*(matrix: Mat3; pivot: Vec2): Mat3 =
  translate(pivot) * matrix * translate(-pivot)


proc rescaled*(matrix: Mat3; scale: float32): Mat3 =
  scale(vec2(scale, scale)) * matrix * scale(vec2(1 / scale, 1 / scale))


proc shift*(matrix: Mat3): Vec2 =
  vec2(matrix[2, 0], matrix[2, 1])


proc isTranslation*(matrix: Mat3): bool =
  let first = matrix[0] - vec3(1, 0, 0)
  let second = matrix[1] - vec3(0, 1, 0)
  let depth = abs(matrix[2, 2] - 1)
  max(max(first.length, second.length), depth) <= linearTolerance


proc isIdentity*(matrix: Mat3): bool =
  matrix.isTranslation and matrix.shift.length <= shiftTolerance


proc isInvertible*(matrix: Mat3): bool =
  abs(matrix.determinant) > smallestDeterminant


proc linear*(matrix: Mat3; vector: Vec2): Vec2 =
  vec2(
    matrix[0, 0] * vector.x + matrix[1, 0] * vector.y,
    matrix[0, 1] * vector.x + matrix[1, 1] * vector.y
  )


proc project*(matrix: Mat3; point: Vec2): tuple[visible: bool, point: Vec2] =
  let projected = matrix * vec3(point.x, point.y, 1)

  if projected.z < smallestDepth:
    return

  (true, projected.xy / projected.z)


proc extent*(matrix: Mat3; low, high: Vec2): Extent =
  result = Extent(bounded: true, low: vec2(Inf, Inf), high: vec2(-Inf, -Inf))

  for corner in [low, vec2(high.x, low.y), high, vec2(low.x, high.y)]:
    let projected = matrix.project(corner)
    result.bounded = result.bounded and projected.visible
    result.low = min(result.low, projected.point)
    result.high = max(result.high, projected.point)


{.pop.}
