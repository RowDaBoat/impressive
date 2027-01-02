{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/importutils
import std/tables
import vmath
import chroma
import ../drawlist
import ../gizmoscene
import ../gizmosolids
import ../image
import ../core {.all.}

privateAccess(Ui)
privateAccess(Mouse)
privateAccess(Bounds)

export gizmoscene.Paint, gizmoscene.GridPaint, gizmoscene.Arrow, gizmoscene.arrow
export gizmoscene.SpaceKnot, gizmoscene.knot, gizmoscene.noPoint
export gizmoscene.ClipDepth

type
  Gizmos* = ref object
    matrix*: Mat4
    ui: ptr Ui
    scene: GizmoScene
    parent: int
    grip: int
    pixels: float32

  Ray* = object
    origin*: Vec3
    direction*: Vec3


proc gizmos*(
  ui: var Ui;
  view, projection: Mat4;
  depth = Image();
  clipDepth = zeroToOne
): Gizmos =
  let scene = GizmoScene(view: view, projection: projection, depth: depth.id, clipDepth: clipDepth)
  Gizmos(matrix: mat4(), ui: addr ui, scene: scene, parent: ui.gizmosAt(scene), grip: noGrip)


proc area(gizmos: Gizmos): ClipRect =
  let id = gizmos.ui.nodes[gizmos.parent].id
  let bounds = gizmos.ui.previousBounds.getOrDefault(id)
  ClipRect(position: bounds.position, size: bounds.size)


proc unprojected(inverse: Mat4; device: Vec2; depth: float32): Vec3 =
  let point = inverse * vec4(device.x, device.y, depth, 1)
  point.xyz / point.w


proc rayAt*(gizmos: Gizmos; point: Vec2): Ray =
  let area = gizmos.area

  if area.isEmpty:
    return

  let fraction = (point - area.position) / area.size
  let device = vec2(fraction.x * 2 - 1, 1 - fraction.y * 2)
  let inverse = gizmos.scene.clipMatrix.inverse
  let near = inverse.unprojected(device, 0)
  Ray(origin: near, direction: normalize(inverse.unprojected(device, 0.5) - near))


proc ray*(gizmos: Gizmos): Ray =
  gizmos.rayAt(gizmos.ui.mouse.position)


proc add(gizmos: Gizmos; shape: GizmoShape) =
  var placed = shape
  placed.matrix = gizmos.matrix
  placed.pixels = gizmos.pixels
  placed.grip = gizmos.grip
  gizmos.scene.shapes.add placed


proc polyline*(
  gizmos: Gizmos;
  points: openArray[Vec3];
  paint = Paint();
  closed = false;
  arrowTail, arrowHead = Arrow()
) =
  gizmos.add GizmoShape(
    kind: pathShape,
    points: @points,
    closed: closed,
    paint: paint,
    arrowTail: arrowTail,
    arrowHead: arrowHead
  )


proc line*(gizmos: Gizmos; start, finish: Vec3; paint = Paint(); arrowTail, arrowHead = Arrow()) =
  gizmos.polyline([start, finish], paint, false, arrowTail, arrowHead)


proc bezier*(gizmos: Gizmos; knots: openArray[SpaceKnot]; paint = Paint(); arrowTail, arrowHead = Arrow()) =
  gizmos.add GizmoShape(
    kind: curveShape,
    knots: @knots,
    paint: paint,
    arrowTail: arrowTail,
    arrowHead: arrowHead
  )


proc circle*(gizmos: Gizmos; radius: float32; paint = Paint()) =
  gizmos.add GizmoShape(kind: circleShape, radius: radius, paint: paint)


proc plane*(gizmos: Gizmos; size: Vec2; paint = Paint()) =
  let half = size / 2
  gizmos.polyline([
    vec3(-half.x, 0, -half.y),
    vec3(-half.x, 0, half.y),
    vec3(half.x, 0, half.y),
    vec3(half.x, 0, -half.y)
  ], paint, closed = true)


proc box*(gizmos: Gizmos; size: Vec3; paint = Paint()) =
  gizmos.add GizmoShape(kind: solidShape, solid: size.boxSolid, paint: paint)


proc knob(gizmos: Gizmos; center: Vec3; size: float32; paint: Paint) =
  let solid = vec3(size, size, size).boxSolid

  for point in solid.points.mitems:
    point += center

  gizmos.add GizmoShape(kind: solidShape, solid: solid, paint: paint)


proc mesh*(gizmos: Gizmos; vertices: openArray[Vec3]; indices: openArray[SomeInteger]; paint = Paint()) =
  gizmos.add GizmoShape(kind: solidShape, solid: meshSolid(vertices, indices), paint: paint)


proc round(gizmos: Gizmos; form: RoundForm; paint: Paint) =
  gizmos.add GizmoShape(kind: roundShape, form: form, paint: paint)


proc sphere*(gizmos: Gizmos; radius: float32; paint = Paint()) =
  gizmos.round(RoundForm(kind: sphereForm, fromRadius: radius), paint)


proc hemisphere*(gizmos: Gizmos; radius: float32; paint = Paint(); caps = true) =
  gizmos.round(RoundForm(kind: hemisphereForm, fromRadius: radius, caps: caps), paint)


proc cylinder*(gizmos: Gizmos; radius, height: float32; paint = Paint(); caps = true) =
  let form = RoundForm(kind: cylinderForm, fromRadius: radius, toRadius: radius, height: height, caps: caps)
  gizmos.round(form, paint)


proc capsule*(gizmos: Gizmos; radius, height: float32; paint = Paint()) =
  gizmos.round(RoundForm(kind: capsuleForm, fromRadius: radius, height: height), paint)


proc cone*(gizmos: Gizmos; fromRadius, toRadius, height: float32; paint = Paint(); caps = true) =
  let form = RoundForm(kind: coneForm, fromRadius: fromRadius, toRadius: toRadius, height: height, caps: caps)
  gizmos.round(form, paint)


proc grid*(gizmos: Gizmos; step = 1'f32; majorEvery = 10; fade = 200'f32; paint = GridPaint()) =
  gizmos.add GizmoShape(kind: gridShape, step: step, majorEvery: majorEvery, fade: fade, gridPaint: paint)


proc openGrip*(gizmos: Gizmos; key: Hash): Handle =
  result = gizmos.ui[].gripAt(gizmos.scene, gizmos.parent, key)
  gizmos.grip = gizmos.scene.grips.high


proc closeGrip*(gizmos: Gizmos) =
  gizmos.grip = noGrip


template grip*(gizmos: Gizmos; key: typed; body: untyped): Handle =
  let handle = gizmos.openGrip(hash(key))
  body
  gizmos.closeGrip()
  handle


{.pop.}
