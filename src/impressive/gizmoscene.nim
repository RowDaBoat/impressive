{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import vmath
import chroma
import gizmosolids
import image

type
  ClipDepth* = enum
    zeroToOne, negativeOneToOne

  Paint* = object
    stroke* = color(1, 1, 1, 1)
    strokeWidth* = 1.5'f32
    fill* = color(0, 0, 0, 0)
    behind* = 0.25'f32

  GridPaint* = object
    minor* = color(1, 1, 1, 0.12)
    major* = color(1, 1, 1, 0.3)
    strokeWidth* = 1'f32
    behind* = 0'f32

  Arrow* = object
    length*: float32
    radius*: float32

  SpaceKnot* = object
    point*: Vec3
    before*, after*: Vec3
    hasBefore*, hasAfter*: bool

  GizmoShapeKind* = enum
    pathShape, curveShape, circleShape, roundShape, solidShape, gridShape

  GizmoShape* = object
    matrix*: Mat4
    pixels*: float32
    paint*: Paint
    grip*: int
    arrowTail*, arrowHead*: Arrow
    case kind*: GizmoShapeKind
    of pathShape:
      points*: seq[Vec3]
      closed*: bool
    of curveShape:
      knots*: seq[SpaceKnot]
    of circleShape:
      radius*: float32
    of roundShape:
      form*: RoundForm
    of solidShape:
      solid*: Solid
    of gridShape:
      step*: float32
      majorEvery*: int
      fade*: float32
      gridPaint*: GridPaint

  GizmoScene* = ref object
    view*: Mat4
    projection*: Mat4
    clipDepth*: ClipDepth
    depth*: ImageId
    shapes*: seq[GizmoShape]
    grips*: seq[Hash]

const
  noGrip* = -1
  noPoint* = vec3(NaN, NaN, NaN)
  halfDepth = mat4(
    1, 0, 0, 0,
    0, 1, 0, 0,
    0, 0, 0.5, 0,
    0, 0, 0.5, 1
  )


proc clipMatrix*(scene: GizmoScene): Mat4 =
  let matrix = scene.projection * scene.view

  if scene.clipDepth == negativeOneToOne:
    return halfDepth * matrix

  matrix


proc arrow*(length, radius: float32): Arrow =
  Arrow(length: length, radius: radius)


proc isSet(point: Vec3): bool =
  point.x == point.x


proc knot*(point: Vec3; before = noPoint; after = noPoint): SpaceKnot =
  SpaceKnot(point: point, before: before, after: after, hasBefore: before.isSet, hasAfter: after.isSet)


{.pop.}
