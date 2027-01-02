{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/math
import std/tables
import vmath
import chroma
import drawlist
import gizmoscene
import gizmosolids
import stroke

type
  GizmoHit* = ref object
    segments*: seq[array[2, Vec2]]
    triangles*: seq[array[3, Vec2]]
    reach*: float32

  Lens = object
    matrix: Mat4
    toward: Vec4
    upright: float32
    area: ClipRect

  ScreenPoint = object
    position: Vec2
    depth: float32

  Run = object
    points: seq[ScreenPoint]
    closed: bool

  Painter = object
    drawList: DrawList
    lens: Lens
    scale: float32
    matrix: Mat4
    eye: Vec4
    flat: bool
    hit: GizmoHit
    area: ClipRect
    texture: uint32
    flipped: bool
    firstVertex: int
    firstIndex: int

  Edge = object
    first, last: int32
    normal: Vec2

  Shell = object
    clips: seq[Vec4]
    points: seq[ScreenPoint]
    front: seq[bool]
    base: uint32

  Walk = object
    edges: seq[SolidEdge]
    links: Table[int32, seq[int]]
    used: seq[bool]

const
  fillMode = -1'f32
  gridMode = -2'f32
  sideRoom = 2'f32
  clipPlanes = 5
  depthBias = 0.002'f32
  closePoints = 0.05'f32
  fillEdge = 0.5'f32
  sharpestMitre = 0.35'f32
  hitSlop = 4'f32
  flatness = 0.05'f32
  curveLimit = 128
  solidLimit = 64
  circleSteps = [16, 24, 32, 48, 64, 96, 128]


proc newLens(scene: GizmoScene; area: ClipRect): Lens =
  let matrix = scene.clipMatrix
  let eye = scene.view.inverse * vec4(0, 0, 0, 1)
  Lens(matrix: matrix, toward: matrix * eye, upright: abs(scene.projection[1, 1]), area: area)


proc planeDistance(point: Vec4; plane: int): float32 =
  case plane
  of 0: point.z
  of 1: point.w * sideRoom - point.x
  of 2: point.w * sideRoom + point.x
  of 3: point.w * sideRoom - point.y
  else: point.w * sideRoom + point.y


proc towardInside(inside, outside: Vec4; insideDistance, outsideDistance: float32): Vec4 =
  inside + (outside - inside) * (insideDistance / (insideDistance - outsideDistance))


proc clipSegment(start, finish: var Vec4): bool =
  for plane in 0 ..< clipPlanes:
    let first = start.planeDistance(plane)
    let last = finish.planeDistance(plane)

    if first < 0 and last < 0:
      return false

    if first < 0:
      start = finish.towardInside(start, last, first)
    elif last < 0:
      finish = start.towardInside(finish, first, last)

  true


proc clipAt(polygon: seq[Vec4]; plane: int): seq[Vec4] =
  for index, point in polygon:
    let next = polygon[(index + 1) mod polygon.len]
    let current = point.planeDistance(plane)
    let following = next.planeDistance(plane)

    if current >= 0:
      result.add point

    if current >= 0 and following < 0:
      result.add point.towardInside(next, current, following)
    elif current < 0 and following >= 0:
      result.add next.towardInside(point, following, current)


proc clipPolygon(polygon: seq[Vec4]): seq[Vec4] =
  result = polygon

  for plane in 0 ..< clipPlanes:
    result = result.clipAt(plane)


proc depthOf(lens: Lens; point: Vec4): float32 =
  let nearer = point * (1 - depthBias) + lens.toward * depthBias

  if nearer.w <= 0:
    return 0

  nearer.z / nearer.w


proc onScreen(lens: Lens; point: Vec4): ScreenPoint =
  let device = point.xy / point.w
  let fraction = vec2(device.x * 0.5 + 0.5, 0.5 - device.y * 0.5)
  ScreenPoint(position: lens.area.position + fraction * lens.area.size, depth: lens.depthOf(point))


proc pixelsPerUnit(lens: Lens; point: Vec4): float32 =
  lens.upright * lens.area.size.y * 0.5 / max(abs(point.w), 1e-6)


proc turned(direction: Vec2): Vec2 =
  vec2(-direction.y, direction.x)


proc append(run: var Run; point: ScreenPoint) =
  if run.points.len > 0 and length(run.points[^1].position - point.position) < closePoints:
    return

  run.points.add point


proc closeLoop(runs: var seq[Run]; unbroken: bool) =
  if not unbroken or runs.len != 1 or runs[0].points.len < 3:
    return

  runs[0].closed = true

  if length(runs[0].points[0].position - runs[0].points[^1].position) < closePoints:
    discard runs[0].points.pop()


proc runsOf(lens: Lens; points: openArray[Vec4]; closed: bool): seq[Run] =
  var broken = true
  var unbroken = closed
  let count = if closed: points.len else: points.len - 1

  for index in 0 ..< count:
    var start = points[index]
    var finish = points[(index + 1) mod points.len]
    let original = (start, finish)
    let visible = clipSegment(start, finish)

    if visible and (broken or start != original[0]):
      result.add Run(points: @[lens.onScreen(start)])

    if visible:
      result[^1].append lens.onScreen(finish)

    broken = not visible or finish != original[1]
    unbroken = unbroken and visible and not broken

  result.closeLoop(unbroken)


proc addHit(painter: var Painter; first, last: Vec2) =
  if painter.hit != nil:
    painter.hit.segments.add [first / painter.scale, last / painter.scale]


proc addHit(painter: var Painter; first, second, third: Vec2) =
  if painter.hit != nil:
    painter.hit.triangles.add [first / painter.scale, second / painter.scale, third / painter.scale]


proc showFills(painter: var Painter) =
  painter.drawList.addGizmos(
    painter.firstVertex,
    painter.firstIndex,
    painter.area,
    painter.texture,
    painter.flipped
  )
  painter.firstVertex = painter.drawList.vertices.len
  painter.firstIndex = painter.drawList.indices.len


proc drawRun(painter: var Painter; run: Run; brush: Brush) =
  let count = if run.closed or run.points.len == 1: run.points.len else: run.points.len - 1
  let first = painter.drawList.strokes.len
  var spans: seq[Span]

  for index in 0 ..< count:
    let start = run.points[index]
    let finish = run.points[(index + 1) mod run.points.len]
    spans.add straightSpan(start.position, finish.position, vec2(start.depth, finish.depth))
    painter.addHit(start.position, finish.position)

  painter.showFills()
  painter.drawList.addRun(spans, brush, run.closed)
  painter.drawList.addStrokes(first, painter.area, painter.texture, painter.flipped)


proc strokes(paint: Paint): bool =
  paint.stroke.a > 0 and paint.strokeWidth > 0


proc fills(paint: Paint): bool =
  paint.fill.a > 0


proc strokeClips(painter: var Painter; points: openArray[Vec4]; closed: bool; paint: Paint) =
  if not paint.strokes or points.len < 2:
    return

  let brush = brush(paint.stroke, paint.strokeWidth * painter.scale, behind = paint.behind)

  if painter.hit != nil:
    painter.hit.reach = max(painter.hit.reach, paint.strokeWidth * 0.5 + hitSlop)

  for run in painter.lens.runsOf(points, closed):
    painter.drawRun(run, brush)


proc clipsOf(painter: Painter; points: openArray[Vec3]): seq[Vec4] =
  let matrix = painter.lens.matrix * painter.matrix

  for point in points:
    result.add matrix * vec4(point, 1)


proc strokePath(painter: var Painter; points: openArray[Vec3]; closed: bool; paint: Paint) =
  painter.strokeClips(painter.clipsOf(points), closed, paint)


proc faces(solid: Solid; face: SolidFace; eye: Vec4): bool =
  let corner = solid.points[face[0]]
  let normal = cross(solid.points[face[1]] - corner, solid.points[face[2]] - corner)
  dot(normal, eye.xyz) - dot(normal, corner) * eye.w > 0


proc newShell(painter: Painter; solid: Solid): Shell =
  result.clips = painter.clipsOf(solid.points)

  for face in solid.topology.faces:
    result.front.add solid.faces(face, painter.eye)


proc crossesNear(shell: Shell): bool =
  for point in shell.clips:
    if point.z < 0 or point.w <= 0:
      return true


proc hasFace(shell: Shell; face: int32; front: bool): bool =
  face != noFace and shell.front[face] == front


proc corners(face: SolidFace): int =
  if face[2] == face[3]: 3 else: 4


proc runsAlong(face: SolidFace; first, last: int32): bool =
  let count = face.corners

  for corner in 0 ..< count:
    if face[corner] == first and face[(corner + 1) mod count] == last:
      return true


proc addFillVertex(painter: var Painter; point: ScreenPoint; offset: Vec2; distance: float32; brush: Brush) =
  painter.drawList.vertices.add Vertex(
    position: point.position + offset,
    color: brush.color,
    local: vec2(distance, 0),
    size: vec2(0, point.depth),
    radii: vec4(brush.behind, 0, 0, 0),
    border: fillMode
  )


proc addFace(painter: var Painter; shell: Shell; face: SolidFace): float32 =
  for corner in 2 ..< face.corners:
    let first = shell.points[face[0]].position
    let second = shell.points[face[corner - 1]].position
    let third = shell.points[face[corner]].position
    painter.drawList.indices.add [
      shell.base + face[0].uint32,
      shell.base + face[corner - 1].uint32,
      shell.base + face[corner].uint32
    ]
    painter.addHit(first, second, third)
    result += turn(first, second, third)


proc rim(shell: Shell; solid: Solid; front: bool; side: float32): seq[Edge] =
  for edge in solid.topology.edges:
    let left = shell.hasFace(edge.left, front)
    let right = shell.hasFace(edge.right, front)
    let folded = edge.left != noFace and edge.right != noFace
    let along = shell.points[edge.last].position - shell.points[edge.first].position
    let span = length(along)

    if left != right and span > 1e-4 and (front or not folded):
      let face = solid.topology.faces[if left: edge.left else: edge.right]
      let direction = if face.runsAlong(edge.first, edge.last): side else: -side
      result.add Edge(first: edge.first, last: edge.last, normal: along.turned / span * -direction)


proc fringeOffset(push, normal: Vec2): Vec2 =
  let span = length(push)

  if span < 1e-3:
    return normal

  let bisector = push / span
  let alignment = dot(bisector, normal)

  if alignment < sharpestMitre:
    return normal

  bisector / alignment


proc addFringe(painter: var Painter; shell: Shell; edges: seq[Edge]; brush: Brush) =
  var pushes: Table[int32, Vec2]

  for edge in edges:
    for corner in [edge.first, edge.last]:
      pushes.mgetOrPut(corner, vec2(0, 0)) += edge.normal

  for edge in edges:
    let base = painter.drawList.vertices.len.uint32
    let first = shell.points[edge.first]
    let last = shell.points[edge.last]
    painter.addFillVertex(first, pushes[edge.first].fringeOffset(edge.normal), fillEdge, brush)
    painter.addFillVertex(last, pushes[edge.last].fringeOffset(edge.normal), fillEdge, brush)
    painter.drawList.indices.add [
      shell.base + edge.first.uint32,
      base,
      base + 1,
      shell.base + edge.first.uint32,
      base + 1,
      shell.base + edge.last.uint32
    ]
    painter.addHit(first.position, last.position)


proc fillFaces(painter: var Painter; solid: Solid; shell: Shell; front: bool; brush: Brush) =
  var area = 0'f32
  painter.firstVertex = min(painter.firstVertex, shell.base.int)

  for index, face in solid.topology.faces:
    if shell.front[index] == front:
      area += painter.addFace(shell, face)

  let side = if area >= 0: 1'f32 else: -1'f32
  painter.addFringe(shell, shell.rim(solid, front, side), brush)


proc fillPolygon(painter: var Painter; polygon: seq[Vec4]; brush: Brush) =
  let base = painter.drawList.vertices.len.uint32
  var points: seq[ScreenPoint]

  for point in polygon:
    points.add painter.lens.onScreen(point)
    painter.addFillVertex(points[^1], vec2(0, 0), -fillEdge, brush)

  for index in 2 ..< points.len:
    painter.drawList.indices.add [base, base + uint32(index - 1), base + index.uint32]
    painter.addHit(points[0].position, points[index - 1].position, points[index].position)


proc polygonOf(shell: Shell; face: SolidFace): seq[Vec4] =
  for corner in 0 ..< face.corners:
    result.add shell.clips[face[corner]]


proc fillClipped(painter: var Painter; solid: Solid; shell: Shell; front: bool; brush: Brush) =
  for index, face in solid.topology.faces:
    if shell.front[index] == front:
      painter.fillPolygon(shell.polygonOf(face).clipPolygon, brush)


proc placeShell(painter: var Painter; shell: var Shell; brush: Brush) =
  shell.base = painter.drawList.vertices.len.uint32

  for point in shell.clips:
    shell.points.add painter.lens.onScreen(point)
    painter.addFillVertex(shell.points[^1], vec2(0, 0), -fillEdge, brush)


proc isDrawn(edge: SolidEdge; solid: Solid; shell: Shell): bool =
  let folded = edge.left != noFace and edge.right != noFace
  let crease = edge.ring >= 0 and solid.creases[edge.ring]
  crease or not folded or shell.front[edge.left] != shell.front[edge.right]


proc edgesOf(solid: Solid; shell: Shell; front: bool): seq[SolidEdge] =
  for edge in solid.topology.edges:
    let inFront = shell.hasFace(edge.left, true) or shell.hasFace(edge.right, true)

    if inFront == front and edge.isDrawn(solid, shell):
      result.add edge


proc newWalk(edges: seq[SolidEdge]): Walk =
  result = Walk(edges: edges, used: newSeq[bool](edges.len))

  for index, edge in edges:
    result.links.mgetOrPut(edge.first, @[]).add index
    result.links.mgetOrPut(edge.last, @[]).add index


proc nextEdge(walk: Walk; corner: int32): int =
  if walk.links[corner].len != 2:
    return -1

  for index in walk.links[corner]:
    if not walk.used[index]:
      return index

  -1


proc follow(walk: var Walk; start: int32; first: int): seq[int32] =
  result = @[start]
  var index = first

  while index >= 0:
    let edge = walk.edges[index]
    walk.used[index] = true
    result.add(if edge.first == result[^1]: edge.last else: edge.first)
    index = walk.nextEdge(result[^1])


proc startsChain(walk: Walk; index: int; corner: int32): bool =
  walk.links[corner].len != 2 and not walk.used[index]


proc chains(edges: seq[SolidEdge]): seq[seq[int32]] =
  var walk = edges.newWalk

  for index, edge in edges:
    if walk.startsChain(index, edge.first):
      result.add walk.follow(edge.first, index)

    if walk.startsChain(index, edge.last):
      result.add walk.follow(edge.last, index)

  for index, edge in edges:
    if not walk.used[index]:
      result.add walk.follow(edge.first, index)


proc strokeEdges(painter: var Painter; solid: Solid; shell: Shell; front: bool; paint: Paint) =
  for chain in solid.edgesOf(shell, front).chains:
    var points: seq[Vec4]

    for corner in chain:
      points.add shell.clips[corner]

    let closed = chain.len > 3 and chain[0] == chain[^1]

    if closed:
      discard points.pop()

    painter.strokeClips(points, closed, paint)


proc drawSolid(painter: var Painter; solid: Solid; paint: Paint; outlined = true) =
  var shell = painter.newShell(solid)
  let brush = Brush(color: paint.fill.rgba, behind: paint.behind)
  let clipped = shell.crossesNear
  let outline = outlined and paint.strokes

  if painter.hit != nil and paint.fills:
    painter.hit.reach = max(painter.hit.reach, hitSlop)

  if paint.fills and not clipped:
    painter.placeShell(shell, brush)

  for front in [false, true]:
    let hidden = not front and solid.topology.closed

    if paint.fills and not hidden and clipped:
      painter.fillClipped(solid, shell, front, brush)
    elif paint.fills and not hidden:
      painter.fillFaces(solid, shell, front, brush)

    if outline:
      painter.strokeEdges(solid, shell, front, paint)


proc largestScale(matrix: Mat4): float32 =
  for column in 0 .. 2:
    result = max(result, length(vec3(matrix[column, 0], matrix[column, 1], matrix[column, 2])))


proc circleSegments(painter: Painter; radius: float32; limit: int): int =
  let center = painter.lens.matrix * painter.matrix * vec4(0, 0, 0, 1)
  let pixels = radius * painter.matrix.largestScale * painter.lens.pixelsPerUnit(center)
  let needed = PI / arccos(clamp(1 - flatness / max(pixels, 0.1), 0, 1))
  result = circleSteps[0]

  for steps in circleSteps:
    if result.float < needed and steps <= limit:
      result = steps


proc drawFlat(painter: var Painter; solid: Solid; paint: Paint) =
  if paint.fills:
    painter.drawSolid(solid, paint, outlined = false)

  painter.strokePath(solid.points, closed = true, paint)


proc drawCircle(painter: var Painter; radius: float32; paint: Paint) =
  let segments = painter.circleSegments(radius, curveLimit)

  if paint.fills:
    painter.drawFlat(radius.diskSolid(segments), paint)
  else:
    painter.strokePath(radius.circlePoints(segments), closed = true, paint)


proc perpendicular(direction: Vec3): Vec3 =
  let helper = if abs(direction.y) < 0.9: vec3(0, 1, 0) else: vec3(1, 0, 0)
  normalize(cross(direction, helper))


proc horizon(eye: Vec4; radius: float32; segments: int): seq[Vec3] =
  let distance = length(eye.xyz)

  if distance <= radius * eye.w:
    return

  let direction = eye.xyz / distance
  let nearness = radius * eye.w / distance
  let center = direction * (radius * nearness)
  let across = direction.perpendicular
  let upward = cross(direction, across)
  let width = radius * sqrt(1 - nearness * nearness)

  for segment in 0 ..< segments:
    let angle = segment.float32 * TAU.float32 / segments.float32
    result.add center + (across * cos(angle) + upward * sin(angle)) * width


proc drawRound(painter: var Painter; form: RoundForm; paint: Paint) =
  let isSphere = form.kind == sphereForm

  if paint.fills or not isSphere:
    painter.drawSolid(form.roundSolid(painter.circleSegments(form.widest, solidLimit)), paint, not isSphere)

  if isSphere and paint.strokes:
    let segments = painter.circleSegments(form.fromRadius, curveLimit)
    painter.strokePath(painter.eye.horizon(form.fromRadius, segments), closed = true, paint)


proc trimmed(points: seq[Vec3]; length: float32): seq[Vec3] =
  var remaining = length
  result = points

  while result.len > 1:
    let last = result.pop()
    let span = length(result[^1] - last)

    if span > remaining:
      result.add last + (result[^1] - last) * (remaining / span)
      return

    remaining -= span


proc reversed(points: seq[Vec3]): seq[Vec3] =
  for index in countdown(points.high, 0):
    result.add points[index]


proc drawArrow(painter: var Painter; base, tip: Vec3; radius: float32; paint: Paint) =
  let axis = tip - base
  let height = length(axis)

  if height <= 0 or not paint.strokes:
    return

  let upward = axis / height
  let across = upward.perpendicular
  let forward = cross(across, upward)
  let center = (base + tip) / 2
  let outer = painter.matrix
  let eye = painter.eye
  let placement = mat4(
    across.x, across.y, across.z, 0,
    upward.x, upward.y, upward.z, 0,
    forward.x, forward.y, forward.z, 0,
    center.x, center.y, center.z, 1
  )
  let form = RoundForm(kind: coneForm, fromRadius: radius, height: height, caps: true)
  painter.matrix = outer * placement
  painter.eye = placement.inverse * eye
  let solid = form.roundSolid(painter.circleSegments(radius, solidLimit))
  painter.drawSolid(solid, Paint(fill: paint.stroke, behind: paint.behind), outlined = false)
  painter.matrix = outer
  painter.eye = eye


proc drawPath(painter: var Painter; path: seq[Vec3]; shape: GizmoShape) =
  var points = path
  let hasTail = shape.arrowTail.length > 0 and points.len > 1
  let hasHead = shape.arrowHead.length > 0 and points.len > 1

  if hasHead:
    points = points.trimmed(shape.arrowHead.length)

  if hasTail:
    points = points.reversed.trimmed(shape.arrowTail.length).reversed

  painter.strokePath(points, closed = false, shape.paint)

  if hasTail and points.len > 0:
    painter.drawArrow(points[0], path[0], shape.arrowTail.radius, shape.paint)

  if hasHead and points.len > 0:
    painter.drawArrow(points[^1], path[^1], shape.arrowHead.radius, shape.paint)


proc curvePoint(points: array[4, Vec3]; t: float32): Vec3 =
  let rest = 1 - t
  points[0] * (rest * rest * rest) + points[1] * (3 * rest * rest * t) +
    points[2] * (3 * rest * t * t) + points[3] * (t * t * t)


proc controls(first, last: SpaceKnot): array[4, Vec3] =
  let start = first.point
  let finish = last.point

  if first.hasAfter and last.hasBefore:
    return [start, first.after, last.before, finish]

  if first.hasAfter or last.hasBefore:
    let control = if first.hasAfter: first.after else: last.before
    return [start, mix(start, control, 2 / 3), mix(finish, control, 2 / 3), finish]

  [start, mix(start, finish, 1 / 3), mix(start, finish, 2 / 3), finish]


proc curveSteps(painter: Painter; points: array[4, Vec3]): int =
  let bend = max(
    length(points[0] - points[1] * 2 + points[2]),
    length(points[1] - points[2] * 2 + points[3])
  )
  var nearest = Inf.float32

  for point in painter.clipsOf(points):
    nearest = min(nearest, max(point.w, 0.01))

  let scale = painter.matrix.largestScale * painter.lens.pixelsPerUnit(vec4(0, 0, 0, nearest))
  clamp(ceil(sqrt(bend * scale * 0.75 / flatness)).int, 1, curveLimit)


proc curvePath(painter: Painter; knots: seq[SpaceKnot]): seq[Vec3] =
  if knots.len > 0:
    result.add knots[0].point

  for index in 0 ..< knots.len - 1:
    let points = controls(knots[index], knots[index + 1])
    let steps = painter.curveSteps(points)

    for step in 1 .. steps:
      result.add points.curvePoint(step.float32 / steps.float32)


proc drawPolyline(painter: var Painter; shape: GizmoShape) =
  if not shape.closed:
    painter.drawPath(shape.points, shape)
    return

  if shape.paint.fills:
    painter.drawFlat(shape.points.polygonSolid, shape.paint)
  else:
    painter.strokePath(shape.points, closed = true, shape.paint)


proc gridCenter(painter: Painter): Vec2 =
  let eye = painter.eye

  if eye.w > 1e-9:
    return vec2(eye.x, eye.z) / eye.w

  let inverse = (painter.lens.matrix * painter.matrix).inverse
  let middle = inverse * vec4(0, 0, 0.5, 1)
  let steepness = if abs(eye.y) > 1e-9: middle.y / eye.y else: 0
  vec2(middle.x - eye.x * steepness, middle.z - eye.z * steepness)


proc gridVertex(point: ScreenPoint; clip: Vec4; place, center: Vec2; shape: GizmoShape; halfWidth: float32): Vertex =
  let inverse = 1 / clip.w
  let major = shape.gridPaint.major
  Vertex(
    position: point.position,
    uv: place * inverse,
    color: shape.gridPaint.minor.rgba,
    local: center,
    size: vec2(halfWidth, point.depth),
    radii: vec4(shape.gridPaint.behind, inverse, max(shape.majorEvery, 1).float32, shape.fade / shape.step),
    border: gridMode,
    tile: vec4(major.r, major.g, major.b, major.a)
  )


proc drawGrid(painter: var Painter; shape: GizmoShape) =
  if shape.step <= 0 or shape.fade <= 0:
    return

  let matrix = painter.lens.matrix * painter.matrix
  let center = painter.gridCenter
  let period = shape.step * max(shape.majorEvery, 1).float32
  let origin = vec2(round(center.x / period), round(center.y / period)) * period
  let inverse = matrix.inverse
  let base = painter.drawList.vertices.len.uint32
  let halfWidth = max(shape.gridPaint.strokeWidth * painter.scale, 1) * 0.5
  var polygon: seq[Vec4]

  for corner in [vec2(-1, -1), vec2(1, -1), vec2(1, 1), vec2(-1, 1)]:
    let place = center + corner * shape.fade
    polygon.add matrix * vec4(place.x, 0, place.y, 1)

  for clip in polygon.clipPolygon:
    let local = inverse * clip
    let place = (vec2(local.x, local.z) / local.w - origin) / shape.step
    let point = painter.lens.onScreen(clip)
    painter.drawList.vertices.add point.gridVertex(clip, place, (center - origin) / shape.step, shape, halfWidth)

  for index in base + 2 ..< painter.drawList.vertices.len.uint32:
    painter.drawList.indices.add [base, index - 1, index]


proc placed(painter: Painter; shape: GizmoShape): Mat4 =
  if shape.pixels <= 0:
    return shape.matrix

  let center = painter.lens.matrix * shape.matrix * vec4(0, 0, 0, 1)
  let size = shape.pixels * painter.scale / painter.lens.pixelsPerUnit(center)
  shape.matrix * scale(vec3(size, size, size))


proc usePlacement(painter: var Painter; placement: Mat4) =
  if painter.matrix == placement:
    return

  let matrix = painter.lens.matrix * placement
  painter.matrix = placement
  painter.flat = abs(matrix.determinant) < 1e-30

  if not painter.flat:
    painter.eye = matrix.inverse * vec4(0, 0, -1, 0)


proc drawShape(painter: var Painter; shape: GizmoShape) =
  painter.usePlacement(painter.placed(shape))

  if painter.flat:
    return

  case shape.kind
  of pathShape: painter.drawPolyline(shape)
  of curveShape: painter.drawPath(painter.curvePath(shape.knots), shape)
  of circleShape: painter.drawCircle(shape.radius, shape.paint)
  of roundShape: painter.drawRound(shape.form, shape.paint)
  of solidShape: painter.drawSolid(shape.solid, shape.paint)
  of gridShape: painter.drawGrid(shape)


proc paintGizmos*(
  drawList: DrawList;
  scene: GizmoScene;
  area: ClipRect;
  scale: float32;
  texture: uint32;
  flipped: bool
): seq[GizmoHit] =
  var painter = Painter(
    drawList: drawList,
    lens: scene.newLens(area),
    scale: scale,
    area: area,
    texture: texture,
    flipped: flipped,
    firstVertex: drawList.vertices.len,
    firstIndex: drawList.indices.len
  )

  for index in 0 ..< scene.grips.len:
    result.add GizmoHit()

  for shape in scene.shapes:
    painter.hit = if shape.grip == noGrip: nil else: result[shape.grip]
    painter.drawShape(shape)

  painter.showFills()


proc covers(triangle: array[3, Vec2]; point: Vec2): bool =
  let first = turn(triangle[0], triangle[1], point)
  let second = turn(triangle[1], triangle[2], point)
  let third = turn(triangle[2], triangle[0], point)
  min(first, min(second, third)) >= 0 or max(first, max(second, third)) <= 0


proc distance(segment: array[2, Vec2]; point: Vec2): float32 =
  let along = segment[1] - segment[0]
  let squared = dot(along, along)
  let fraction = if squared > 0: clamp(dot(point - segment[0], along) / squared, 0, 1) else: 0
  length(point - segment[0] - along * fraction)


proc contains*(hit: GizmoHit; point: Vec2): bool =
  for segment in hit.segments:
    if segment.distance(point) <= hit.reach:
      return true

  for triangle in hit.triangles:
    if triangle.covers(point):
      return true


{.pop.}
