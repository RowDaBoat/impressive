{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/math
import std/tables
import vmath

type
  SolidFace* = array[4, int32]

  SolidEdge* = object
    first*, last*: int32
    left*, right*: int32
    ring*: int32

  Topology* = ref object
    faces*: seq[SolidFace]
    edges*: seq[SolidEdge]
    closed*: bool

  Solid* = ref object
    points*: seq[Vec3]
    topology*: Topology
    creases*: seq[bool]

  RoundKind* = enum
    sphereForm, hemisphereForm, cylinderForm, capsuleForm, coneForm

  RoundForm* = object
    kind*: RoundKind
    fromRadius*, toRadius*: float32
    height*: float32
    caps*: bool

  Profile = object
    rings: seq[Vec2]
    creases: seq[bool]
    startPole, endPole: bool
    startHeight, endHeight: float32

  TopologyKey = tuple[segments, rings: int; startPole, endPole: bool]

const
  noFace* = -1'i32
  boxFaces = [
    [0'i32, 2, 3, 1],
    [4'i32, 5, 7, 6],
    [0'i32, 1, 5, 4],
    [2'i32, 6, 7, 3],
    [0'i32, 4, 6, 2],
    [1'i32, 3, 7, 5]
  ]

var topologies: Table[TopologyKey, Topology]


proc pointStart(key: TopologyKey): int =
  key.startPole.ord


proc pointAt(key: TopologyKey; ring, segment: int): int32 =
  int32(key.pointStart + ring * key.segments + segment mod key.segments)


proc endPoint(key: TopologyKey): int32 =
  int32(key.pointStart + key.rings * key.segments)


proc sideFace(key: TopologyKey; ring, segment: int): int32 =
  let wrapped = (segment + key.segments) mod key.segments
  int32(key.startPole.ord * key.segments + ring * key.segments + wrapped)


proc faceBelow(key: TopologyKey; ring, segment: int): int32 =
  if ring > 0:
    return key.sideFace(ring - 1, segment)

  if key.startPole: int32(segment) else: noFace


proc faceAbove(key: TopologyKey; ring, segment: int): int32 =
  if ring < key.rings - 1:
    return key.sideFace(ring, segment)

  if key.endPole: key.sideFace(key.rings - 1, segment) else: noFace


proc addRing(topology: Topology; key: TopologyKey; ring: int) =
  for segment in 0 ..< key.segments:
    topology.edges.add SolidEdge(
      first: key.pointAt(ring, segment),
      last: key.pointAt(ring, segment + 1),
      left: key.faceBelow(ring, segment),
      right: key.faceAbove(ring, segment),
      ring: ring.int32
    )


proc addSide(topology: Topology; key: TopologyKey; ring: int) =
  for segment in 0 ..< key.segments:
    let low = key.pointAt(ring, segment)
    let high = key.pointAt(ring + 1, segment)
    topology.faces.add [low, high, key.pointAt(ring + 1, segment + 1), key.pointAt(ring, segment + 1)]
    topology.edges.add SolidEdge(
      first: low,
      last: high,
      left: key.sideFace(ring, segment - 1),
      right: key.sideFace(ring, segment),
      ring: -1
    )


proc addPole(topology: Topology; key: TopologyKey; pole: int32; ring, firstFace: int; upward: bool) =
  for segment in 0 ..< key.segments:
    let current = key.pointAt(ring, segment)
    let next = key.pointAt(ring, segment + 1)
    let previousFace = firstFace + (segment + key.segments - 1) mod key.segments
    topology.faces.add(if upward: [pole, next, current, current] else: [pole, current, next, next])
    topology.edges.add SolidEdge(
      first: pole,
      last: current,
      left: previousFace.int32,
      right: int32(firstFace + segment),
      ring: -1
    )


proc newTopology(key: TopologyKey): Topology =
  result = Topology(closed: key.startPole and key.endPole)

  if key.startPole:
    result.addPole(key, 0, 0, 0, upward = false)

  for ring in 0 ..< key.rings - 1:
    result.addSide(key, ring)

  if key.endPole:
    result.addPole(key, key.endPoint, key.rings - 1, result.faces.len, upward = true)

  for ring in 0 ..< key.rings:
    result.addRing(key, ring)


proc topologyOf(key: TopologyKey): Topology =
  if key notin topologies:
    topologies[key] = key.newTopology

  topologies[key]


proc addArc(profile: var Profile; radius, center, start, finish: float32; steps: int) =
  for index in 0 .. steps:
    let angle = start + (finish - start) * index.float32 / steps.float32
    profile.rings.add vec2(cos(angle) * radius, center + sin(angle) * radius)
    profile.creases.add false


proc dropRing(profile: var Profile; index: int) =
  profile.rings.delete(index)
  profile.creases.delete(index)


proc sphereProfile(form: RoundForm; steps: int): Profile =
  let radius = form.fromRadius
  let offset = form.height / 2
  let quarter = PI.float32 / 2
  result = Profile(startPole: true, endPole: true, startHeight: -radius - offset, endHeight: radius + offset)
  result.addArc(radius, -offset, -quarter, 0, steps)
  result.dropRing(0)

  if form.height <= 0:
    result.dropRing(result.rings.high)

  result.addArc(radius, offset, 0, quarter, steps)
  result.dropRing(result.rings.high)


proc hemisphereProfile(form: RoundForm; steps: int): Profile =
  result = Profile(startPole: form.caps, endPole: true, endHeight: form.fromRadius)
  result.addArc(form.fromRadius, 0, 0, PI.float32 / 2, steps)
  result.dropRing(result.rings.high)
  result.creases[0] = true


proc coneProfile(form: RoundForm): Profile =
  let half = form.height / 2
  result = Profile(
    startPole: form.caps or form.fromRadius <= 0,
    endPole: form.caps or form.toRadius <= 0,
    startHeight: -half,
    endHeight: half
  )

  if form.fromRadius > 0:
    result.rings.add vec2(form.fromRadius, -half)
    result.creases.add true

  if form.toRadius > 0:
    result.rings.add vec2(form.toRadius, half)
    result.creases.add true


proc profileOf(form: RoundForm; segments: int): Profile =
  case form.kind
  of sphereForm, capsuleForm: form.sphereProfile(segments div 4)
  of hemisphereForm: form.hemisphereProfile(segments div 4)
  of cylinderForm, coneForm: form.coneProfile


proc widest*(form: RoundForm): float32 =
  max(form.fromRadius, form.toRadius)


proc roundSolid*(form: RoundForm; segments: int): Solid =
  let profile = form.profileOf(segments)
  result = Solid(creases: profile.creases)

  if profile.rings.len == 0:
    result.topology = Topology(closed: true)
    return

  let key = (segments, profile.rings.len, profile.startPole, profile.endPole)
  result.topology = key.topologyOf

  if profile.startPole:
    result.points.add vec3(0, profile.startHeight, 0)

  for ring in profile.rings:
    for segment in 0 ..< segments:
      let angle = segment.float32 * TAU.float32 / segments.float32
      result.points.add vec3(cos(angle) * ring.x, ring.y, sin(angle) * ring.x)

  if profile.endPole:
    result.points.add vec3(0, profile.endHeight, 0)


proc linkEdge(
  topology: Topology;
  links: var Table[(int32, int32), int];
  first, last, face: int32
) =
  let key = (min(first, last), max(first, last))

  if key in links and topology.edges[links[key]].right == noFace:
    topology.edges[links[key]].right = face
    return

  links[key] = topology.edges.len
  topology.edges.add SolidEdge(first: first, last: last, left: face, right: noFace, ring: 0)


proc linkFaces(topology: Topology) =
  var links: Table[(int32, int32), int]

  for index, face in topology.faces:
    let corners = if face[2] == face[3]: 3 else: 4

    for corner in 0 ..< corners:
      topology.linkEdge(links, face[corner], face[(corner + 1) mod corners], index.int32)

  topology.closed = true

  for edge in topology.edges:
    topology.closed = topology.closed and edge.right != noFace


proc meshSolid*(vertices: openArray[Vec3]; indices: openArray[SomeInteger]): Solid =
  assert indices.len mod 3 == 0
  result = Solid(points: @vertices, topology: Topology(), creases: @[true])

  for start in countup(0, indices.len - 3, 3):
    let third = indices[start + 2].int32
    result.topology.faces.add [indices[start].int32, indices[start + 1].int32, third, third]

  result.topology.linkFaces()


proc newBoxTopology(): Topology =
  result = Topology(faces: @boxFaces)
  result.linkFaces()


let boxTopology = newBoxTopology()


proc boxSolid*(size: Vec3): Solid =
  result = Solid(topology: boxTopology, creases: @[true])

  for index in 0 .. 7:
    let corner = vec3(float32(index and 1), float32(index shr 1 and 1), float32(index shr 2 and 1))
    result.points.add (corner - vec3(0.5, 0.5, 0.5)) * size


proc normalOf(points: openArray[Vec3]): Vec3 =
  for index, point in points:
    let next = points[(index + 1) mod points.len]
    result += cross(point - points[0], next - points[0])


proc flattened(points: openArray[Vec3]): seq[Vec2] =
  let normal = points.normalOf
  let size = abs(normal)
  let axis = if size.x >= size.y and size.x >= size.z: 0 elif size.y >= size.z: 1 else: 2
  let first = (axis + 1) mod 3
  let second = (axis + 2) mod 3

  for point in points:
    let across = if normal[axis] >= 0: point[first] else: -point[first]
    result.add vec2(across, point[second])


proc turn*(a, b, c: Vec2): float32 =
  (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


proc covers(a, b, c, point: Vec2): bool =
  turn(a, b, point) >= 0 and turn(b, c, point) >= 0 and turn(c, a, point) >= 0


proc isEar(points: seq[Vec2]; remaining: seq[int32]; position: int): bool =
  let count = remaining.len
  let before = remaining[(position + count - 1) mod count]
  let current = remaining[position]
  let after = remaining[(position + 1) mod count]

  if turn(points[before], points[current], points[after]) <= 0:
    return false

  for index in remaining:
    let own = index in [before, current, after]

    if not own and covers(points[before], points[current], points[after], points[index]):
      return false

  true


proc earOf(points: seq[Vec2]; remaining: seq[int32]): int =
  for position in 0 ..< remaining.len:
    if points.isEar(remaining, position):
      return position


proc triangulated(points: openArray[Vec3]): seq[SolidFace] =
  let flat = points.flattened
  var remaining: seq[int32]

  for index in 0 ..< points.len:
    remaining.add index.int32

  while remaining.len > 2:
    let position = flat.earOf(remaining)
    let before = remaining[(position + remaining.len - 1) mod remaining.len]
    let after = remaining[(position + 1) mod remaining.len]
    result.add [before, remaining[position], after, after]
    remaining.delete(position)


proc flatSolid(points: openArray[Vec3]; faces: seq[SolidFace]): Solid =
  result = Solid(points: @points, topology: Topology(faces: faces), creases: @[true])

  for index in 0 ..< points.len:
    let next = (index + 1) mod points.len
    result.topology.edges.add SolidEdge(first: index.int32, last: next.int32, left: 0, right: noFace)


proc polygonSolid*(points: openArray[Vec3]): Solid =
  if points.len < 3:
    return Solid(topology: Topology())

  points.flatSolid(points.triangulated)


proc planeSolid*(size: Vec2): Solid =
  let half = size / 2
  let corners = [
    vec3(-half.x, 0, -half.y),
    vec3(-half.x, 0, half.y),
    vec3(half.x, 0, half.y),
    vec3(half.x, 0, -half.y)
  ]
  corners.flatSolid(@[[0'i32, 1, 2, 3]])


proc circlePoints*(radius: float32; segments: int): seq[Vec3] =
  for segment in 0 ..< segments:
    let angle = segment.float32 * TAU.float32 / segments.float32
    result.add vec3(cos(angle) * radius, 0, sin(angle) * radius)


proc diskSolid*(radius: float32; segments: int): Solid =
  var faces: seq[SolidFace]

  for index in 1 ..< segments - 1:
    faces.add [0'i32, index.int32, int32(index + 1), int32(index + 1)]

  radius.circlePoints(segments).flatSolid(faces)


{.pop.}
