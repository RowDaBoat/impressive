{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/importutils
import std/math
import vmath
import chroma
import ../drawlist
import ../gizmoscene
import ../core {.all.}
import gizmos {.all.}

privateAccess(Ui)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(GizmoGrab)
privateAccess(Gizmos)

type
  GizmoAxis* = enum
    xAxis, yAxis, zAxis

  GizmoSpace* = enum
    worldSpace, localSpace

  ManipulatorPaint* = object
    axes* = [color(0.93, 0.27, 0.3, 1), color(0.47, 0.76, 0.2, 1), color(0.25, 0.52, 0.96, 1)]
    free* = color(0.92, 0.92, 0.95, 1)
    highlight* = color(1, 0.82, 0.25, 1)
    strokeWidth* = 2.5'f32
    planeOpacity* = 0.35'f32
    behind* = 1'f32

  GizmoDrag* = object
    started*, changed*, finished*: bool
    held*, hovered*: bool
    delta*: Mat4
    offset*: Vec3
    axis*: Vec3
    angle*: float32
    factors*: Vec3

  PartKind = enum
    moveAxis, movePlane, moveFree, turnAxis, turnFree, scaleAxis, scalePlane, scaleEven

  Part = object
    kind: PartKind
    axis: int

  Manipulator = object
    id: Id
    gizmos: Gizmos
    center: Vec3
    axes: array[3, Vec3]
    toward: Vec3
    octant: Vec3
    size: float32
    unit: float32
    paint: ManipulatorPaint
    drag: GizmoDrag

const
  allAxes* = {xAxis, yAxis, zAxis}
  endOnAlignment = 0.985'f32
  edgeOnAlignment = 0.15'f32
  flatRing = 0.2'f32
  thinnestRing = 0.04'f32
  ringSlack = 0.25'f32
  octantSlack = 0.0001'f32
  smallestFactor = 0.001'f32
  axisStart = 0.14'f32
  planeCenter = 0.42'f32
  planeHalf = 0.11'f32
  centerRadius = 0.07'f32
  knobSize = 0.14'f32
  ringSteps = 96
  freeRing = 1.18'f32


proc column(matrix: Mat4; index: int): Vec3 =
  vec3(matrix[index, 0], matrix[index, 1], matrix[index, 2])


proc unitOr(vector, fallback: Vec3): Vec3 =
  let span = length(vector)

  if span < 1e-9:
    return fallback

  vector / span


proc orthonormal(matrix: Mat4): array[3, Vec3] =
  let first = matrix.column(0).unitOr(vec3(1, 0, 0))
  let second = matrix.column(1).unitOr(vec3(0, 1, 0))
  let third = cross(first, second).unitOr(vec3(0, 0, 1))
  [first, cross(third, first), third]


proc basis(axes: array[3, Vec3]): Mat4 =
  mat4(
    axes[0].x, axes[0].y, axes[0].z, 0,
    axes[1].x, axes[1].y, axes[1].z, 0,
    axes[2].x, axes[2].y, axes[2].z, 0,
    0, 0, 0, 1
  )


proc towardEye(gizmos: Gizmos; center: Vec3): Vec3 =
  let eye = gizmos.scene.clipMatrix.inverse * vec4(0, 0, -1, 0)
  normalize(eye.xyz - center * eye.w)


proc unitAt(gizmos: Gizmos; center: Vec3; size: float32): float32 =
  let clip = gizmos.scene.clipMatrix * vec4(center, 1)
  let height = max(gizmos.area.size.y, 1)
  size * 2 * max(abs(clip.w), 1e-6) / (abs(gizmos.scene.projection[1, 1]) * height)


proc viewOctant(axes: array[3, Vec3]; toward: Vec3): Vec3 =
  for index, axis in axes:
    result[index] = if dot(axis, toward) < -octantSlack: -1 else: 1


proc octantOf(ui: Ui; id: Id; axes: array[3, Vec3]; toward: Vec3): Vec3 =
  if ui.gizmoGrab.manipulator == id and ui.mouse.buttons[MouseButton.left].down:
    return ui.gizmoGrab.octant

  viewOctant(axes, toward)


proc newManipulator(
  gizmos: Gizmos;
  pivot: Mat4;
  space: GizmoSpace;
  size: float32;
  paint: ManipulatorPaint
): Manipulator =
  let center = pivot.column(3)
  let world = [vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, 1)]
  let axes = if space == localSpace: pivot.orthonormal else: world
  let toward = gizmos.towardEye(center)
  let id = gizmos.ui[].scopedId(hash((gizmos.ui.nodes[gizmos.parent].id, "manipulator")))
  Manipulator(
    id: id,
    gizmos: gizmos,
    center: center,
    axes: axes,
    toward: toward,
    octant: gizmos.ui[].octantOf(id, axes, toward),
    size: size,
    unit: gizmos.unitAt(center, size),
    paint: paint,
    drag: GizmoDrag(delta: mat4(), factors: vec3(1, 1, 1))
  )


proc planeAxes(axis: int): array[2, int] =
  [(axis + 1) mod 3, (axis + 2) mod 3]


proc axisOf(manipulator: Manipulator; part: Part): Vec3 =
  if part.kind in {moveFree, turnFree, scaleEven}:
    return manipulator.toward

  manipulator.axes[part.axis]


proc dragNormal(manipulator: Manipulator; part: Part): Vec3 =
  let axis = manipulator.axisOf(part)
  let toward = manipulator.toward

  case part.kind
  of moveAxis, scaleAxis:
    cross(axis, cross(toward, axis)).unitOr(toward)
  of movePlane, scalePlane:
    axis
  of turnAxis:
    if abs(dot(axis, toward)) < flatRing: toward else: axis
  of moveFree, turnFree, scaleEven:
    toward


proc planeHit(ray: Ray; center, normal: Vec3): tuple[found: bool, point: Vec3] =
  let slope = dot(ray.direction, normal)

  if abs(slope) < 1e-6:
    return

  let distance = dot(center - ray.origin, normal) / slope

  if distance <= 0:
    return

  (true, ray.origin + ray.direction * distance)


proc ringSide(manipulator: Manipulator; ray: Ray; part: Part): float32 =
  let axis = manipulator.axisOf(part)
  let hit = ray.planeHit(manipulator.center, axis)
  let reach = hit.point - manipulator.center
  let onRing = hit.found and abs(length(reach) / manipulator.unit - 1) < ringSlack
  let behind = dot(reach, manipulator.toward) < 0

  if onRing and behind and abs(dot(axis, manipulator.toward)) > thinnestRing:
    return -1

  1


proc grab(manipulator: var Manipulator; handle: Handle; part: Part) =
  let normal = manipulator.dragNormal(part)
  let ray = manipulator.gizmos.rayAt(manipulator.gizmos.ui.mouse.buttons[MouseButton.left].pressPosition)
  let hit = ray.planeHit(manipulator.center, normal)
  manipulator.drag.started = true
  manipulator.gizmos.ui.gizmoGrab = GizmoGrab(
    id: handle.id,
    manipulator: manipulator.id,
    center: manipulator.center,
    axes: manipulator.axes,
    anchor: if hit.found: hit.point else: manipulator.center,
    normal: normal,
    unit: manipulator.unit,
    side: if part.kind == turnAxis: manipulator.ringSide(ray, part) else: 1,
    octant: manipulator.octant
  )


proc around(matrix: Mat4; center: Vec3): Mat4 =
  translate(center) * matrix * translate(-center)


proc turning(axis: Vec3; angle: float32): Mat4 =
  let first = vec3(1, 0, 0)
  let second = vec3(0, 1, 0)
  let third = vec3(0, 0, 1)
  var columns: array[3, Vec3]

  for index, direction in [first, second, third]:
    columns[index] = direction * cos(angle) + cross(axis, direction) * sin(angle) +
      axis * (dot(axis, direction) * (1 - cos(angle)))

  columns.basis


proc move(drag: var GizmoDrag; grab: GizmoGrab; part: Part; moved: Vec3) =
  let along = grab.axes[part.axis]
  drag.offset = if part.kind == moveAxis: along * dot(moved, along) else: moved
  drag.delta = translate(drag.offset)


proc rawAngle(grab: GizmoGrab; axis, point: Vec3): float32 =
  let start = grab.anchor - grab.center
  let current = point - grab.center

  if abs(dot(grab.normal, axis)) < 0.999:
    return dot(point - grab.anchor, normalize(cross(axis, grab.normal))) * grab.side / grab.unit

  arctan2(dot(axis, cross(start, current)), dot(start, current))


proc unwound(raw, previous: float32): float32 =
  raw + round((previous - raw) / TAU.float32) * TAU.float32


proc turn(drag: var GizmoDrag; grab: var GizmoGrab; part: Part; point: Vec3) =
  let axis = if part.kind == turnFree: grab.normal else: grab.axes[part.axis]
  let raw = grab.rawAngle(axis, point)
  let winds = abs(dot(grab.normal, axis)) >= 0.999
  grab.angle = if winds: raw.unwound(grab.angle) else: raw
  drag.axis = axis
  drag.angle = grab.angle
  drag.delta = axis.turning(grab.angle).around(grab.center)


proc ratio(grab: GizmoGrab; direction, point: Vec3): float32 =
  let start = dot(grab.anchor - grab.center, direction)

  if abs(start) < 1e-9:
    return 1

  max(dot(point - grab.center, direction) / start, smallestFactor)


proc evenRatio(manipulator: Manipulator; grab: GizmoGrab; point: Vec3): float32 =
  let inverse = manipulator.gizmos.scene.view.inverse
  let diagonal = inverse.column(0) + inverse.column(1)
  max(1 + dot(point - grab.anchor, diagonal) / grab.unit, smallestFactor)


proc resize(manipulator: var Manipulator; grab: GizmoGrab; part: Part; point: Vec3) =
  let sides = part.axis.planeAxes
  var factors = vec3(1, 1, 1)

  case part.kind
  of scaleAxis:
    factors[part.axis] = grab.ratio(grab.axes[part.axis], point)
  of scalePlane:
    let factor = grab.ratio(grab.axes[sides[0]] + grab.axes[sides[1]], point)
    factors[sides[0]] = factor
    factors[sides[1]] = factor
  else:
    let factor = manipulator.evenRatio(grab, point)
    factors = vec3(factor, factor, factor)

  let basis = grab.axes.basis
  manipulator.drag.factors = factors
  manipulator.drag.delta = (basis * scale(factors) * basis.transpose).around(grab.center)


proc follow(manipulator: var Manipulator; part: Part) =
  let ui = manipulator.gizmos.ui
  let grab = ui.gizmoGrab
  let hit = manipulator.gizmos.ray.planeHit(grab.center, grab.normal)

  if not hit.found:
    return

  manipulator.drag.changed = ui.mouse.motion != vec2(0, 0)

  case part.kind
  of moveAxis, movePlane, moveFree: manipulator.drag.move(grab, part, hit.point - grab.anchor)
  of turnAxis, turnFree: manipulator.drag.turn(ui.gizmoGrab, part, hit.point)
  of scaleAxis, scalePlane, scaleEven: manipulator.resize(grab, part, hit.point)


proc update(manipulator: var Manipulator; handle: Handle; part: Part) =
  let ui = manipulator.gizmos.ui
  manipulator.drag.hovered = manipulator.drag.hovered or handle.hovered

  if handle.mouseDown:
    manipulator.grab(handle, part)

  if ui.gizmoGrab.id != handle.id:
    return

  manipulator.follow(part)
  manipulator.drag.held = handle.held
  manipulator.drag.finished = not handle.held

  if manipulator.drag.finished:
    ui.gizmoGrab = GizmoGrab()


proc open(manipulator: var Manipulator; part: Part): Handle =
  result = manipulator.gizmos.openGrip(hash((part.kind, part.axis)))
  manipulator.update(result, part)


proc isGrabbed(manipulator: Manipulator; handle: Handle): bool =
  manipulator.gizmos.ui.gizmoGrab.id == handle.id


proc partPaint(manipulator: Manipulator; handle: Handle; base: Color): Paint =
  let idle = manipulator.gizmos.ui.gizmoGrab.id == 0
  let lit = manipulator.isGrabbed(handle) or idle and handle.hovered
  let tone = if lit: manipulator.paint.highlight else: base
  Paint(stroke: tone, strokeWidth: manipulator.paint.strokeWidth, behind: manipulator.paint.behind)


proc filled(paint: Paint; opacity: float32): Paint =
  result = paint
  result.fill = color(paint.stroke.r, paint.stroke.g, paint.stroke.b, paint.stroke.a * opacity)


proc solid(paint: Paint): Paint =
  Paint(fill: paint.stroke, strokeWidth: 0, behind: paint.behind)


proc alignment(manipulator: Manipulator; axis: int): float32 =
  abs(dot(manipulator.axes[axis], manipulator.toward))


proc place(manipulator: Manipulator; axes: array[3, Vec3]) =
  manipulator.gizmos.matrix = translate(manipulator.center) * axes.basis
  manipulator.gizmos.pixels = manipulator.size


proc unitAxis(axis: int; length = 1'f32): Vec3 =
  result[axis] = length


proc drawAxis(manipulator: var Manipulator; kind: PartKind; axis: int) =
  let gizmos = manipulator.gizmos
  let handle = manipulator.open(Part(kind: kind, axis: axis))
  let hidden = manipulator.alignment(axis) > endOnAlignment and not manipulator.isGrabbed(handle)
  let paint = manipulator.partPaint(handle, manipulator.paint.axes[axis])

  if not hidden and kind == moveAxis:
    gizmos.line(unitAxis(axis, axisStart), unitAxis(axis), paint, arrowHead = arrow(0.24, 0.075))
  elif not hidden:
    gizmos.line(unitAxis(axis, axisStart), unitAxis(axis, 0.93), paint)
    gizmos.knob(unitAxis(axis, 0.93), knobSize, paint.solid)

  gizmos.closeGrip()


proc awayAxes(manipulator: Manipulator; axes: set[GizmoAxis]): set[GizmoAxis] =
  for axis in axes:
    if manipulator.octant[axis.ord] < 0:
      result.incl axis


proc drawPlane(manipulator: var Manipulator; kind: PartKind; axis: int) =
  let handle = manipulator.open(Part(kind: kind, axis: axis))
  let hidden = manipulator.alignment(axis) < edgeOnAlignment and not manipulator.isGrabbed(handle)
  let paint = manipulator.partPaint(handle, manipulator.paint.axes[axis]).filled(manipulator.paint.planeOpacity)
  let sides = axis.planeAxes
  let octant = if kind == movePlane: manipulator.octant else: vec3(1, 1, 1)
  var corners: seq[Vec3]

  for (across, upward) in [(-1, -1), (1, -1), (1, 1), (-1, 1)]:
    let first = unitAxis(sides[0], planeCenter + planeHalf * across.float32)
    let second = unitAxis(sides[1], planeCenter + planeHalf * upward.float32)
    corners.add (first + second) * octant

  if not hidden:
    manipulator.gizmos.polyline(corners, paint, closed = true)

  manipulator.gizmos.closeGrip()


proc drawCenter(manipulator: var Manipulator; kind: PartKind) =
  let handle = manipulator.open(Part(kind: kind))
  let paint = manipulator.partPaint(handle, manipulator.paint.free)

  if kind == moveFree:
    manipulator.gizmos.sphere(centerRadius, paint.solid)
  else:
    manipulator.gizmos.knob(vec3(0, 0, 0), knobSize, paint.solid)

  manipulator.gizmos.closeGrip()


proc ringPoints(axis: Vec3; radius: float32): seq[Vec3] =
  let helper = if abs(axis.y) < 0.9: vec3(0, 1, 0) else: vec3(1, 0, 0)
  let across = normalize(cross(axis, helper))
  let upward = cross(across, axis)

  for step in 0 ..< ringSteps:
    let angle = step.float32 * TAU.float32 / ringSteps.float32
    result.add (across * cos(angle) + upward * sin(angle)) * radius


proc drawRing(manipulator: var Manipulator; kind: PartKind; axis: int; radius: float32) =
  let part = Part(kind: kind, axis: axis)
  let handle = manipulator.open(part)
  let base = if kind == turnFree: manipulator.paint.free else: manipulator.paint.axes[axis]
  let points = manipulator.axisOf(part).ringPoints(radius)
  manipulator.gizmos.polyline(points, manipulator.partPaint(handle, base), closed = true)
  manipulator.gizmos.closeGrip()


proc finish(manipulator: Manipulator; matrix: Mat4): GizmoDrag =
  manipulator.gizmos.matrix = matrix
  manipulator.gizmos.pixels = 0
  manipulator.drag


proc translate*(
  gizmos: Gizmos;
  pivot: Mat4;
  space = worldSpace;
  axes = allAxes;
  planes = allAxes;
  free = true;
  size = 96'f32;
  paint = ManipulatorPaint()
): GizmoDrag =
  let matrix = gizmos.matrix
  var manipulator = gizmos.newManipulator(pivot, space, size, paint)
  manipulator.place(manipulator.axes)
  let away = manipulator.awayAxes(axes)

  for axis in away:
    manipulator.drawAxis(moveAxis, axis.ord)

  for plane in planes:
    manipulator.drawPlane(movePlane, plane.ord)

  for axis in axes - away:
    manipulator.drawAxis(moveAxis, axis.ord)

  if free:
    manipulator.drawCenter(moveFree)

  manipulator.finish(matrix)


proc rotate*(
  gizmos: Gizmos;
  pivot: Mat4;
  space = worldSpace;
  axes = allAxes;
  free = true;
  size = 96'f32;
  paint = ManipulatorPaint()
): GizmoDrag =
  let matrix = gizmos.matrix
  var manipulator = gizmos.newManipulator(pivot, space, size, paint)
  manipulator.place([vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, 1)])

  if free:
    manipulator.drawRing(turnFree, 0, freeRing)

  for axis in axes:
    manipulator.drawRing(turnAxis, axis.ord, 1)

  manipulator.finish(matrix)


proc scale*(
  gizmos: Gizmos;
  pivot: Mat4;
  space = localSpace;
  axes = allAxes;
  planes = allAxes;
  even = true;
  size = 96'f32;
  paint = ManipulatorPaint()
): GizmoDrag =
  let matrix = gizmos.matrix
  var manipulator = gizmos.newManipulator(pivot, space, size, paint)
  manipulator.place(manipulator.axes)

  for plane in planes:
    manipulator.drawPlane(scalePlane, plane.ord)

  for axis in axes:
    manipulator.drawAxis(scaleAxis, axis.ord)

  if even:
    manipulator.drawCenter(scaleEven)

  manipulator.finish(matrix)


{.pop.}
