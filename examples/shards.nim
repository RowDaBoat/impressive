{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
import std/json
import std/jsonutils
import std/math
import std/strutils
import nglfw
import opengl
import impressive
import impressive/renderers/gl
import impressive/platforms/glfw

const
  pane = class("pane")
  artwork = class("artwork")
  facet = class("facet")
  headline = class("headline")
  frameCounter = class("frameCounter")
  panel = class("panel")
  controlRow = class("controlRow")
  field = class("field")
  amount = class("amount")
  caption = class("caption")
  sectionList = class("sectionList")
  designSize = vec2(1440, 900)
  impact = vec2(900, 530)
  gridCorner = vec2(540, 60)
  gridStep = 100'f32
  gridColumns = 9
  gridRows = 8
  maskPadding = 3'f32
  maskSamples = 4
  waveStep = 40'f32
  springSpeed = 12'f32
  settled = 0.001'f32
  rateInterval = 0.5'f32
  noShard = -1
  leftShard = 0
  rightShard = 1
  crownShard = 3
  pieceExtent = 1200'f32
  fontData = staticRead("fonts/Roboto-Medium.ttf")
  displayData = staticRead("fonts/OpenSansCondensed-ExtraBold.ttf")
  monoData = staticRead("fonts/JetBrainsMono-Bold.ttf")
  crownData = staticRead("images/nimcrown.png")
  logoData = staticRead("images/nimlogo.png")

type
  Motion = object
    travel = 32'f32
    rotation = 1.03'f32
    tilt = 0.07030883431434631'f32
    speed = 4.940673828125'f32

  WaveSettings = object
    position = vec2(820, 730)
    amplitude = 36'f32
    wavelength = 560'f32
    spacing = 44'f32
    speed = -0.95'f32
    phase: float32
    rotation = -30.963756'f32
    width = 6'f32
    count = 5

  View = object
    size: Vec2
    stretch: Vec2
    scale: float32
    motion: Motion
    wavePhase: float32
    waves: WaveSettings

  EffectGeometry = object
    softness: float32
    offset: Vec2

  InsetSettings = object
    geometry = EffectGeometry(softness: 35.044921875, offset: vec2(0.171875, 0.40234375))
    opacity = 0.802001953125'f32
    color = color(0.76, 0.68, 0.94)
    matchBorder = true

  ShadowSettings = object
    geometry = EffectGeometry(softness: 6.978515625, offset: vec2(-7.83984375, 13))
    opacity = 1'f32
    color = color(0.005, 0.01, 0.025)

  BorderSettings = object
    width = 0.54620361328125'f32
    opacity = 0.498077392578125'f32
    glowWidth = 1.51904296875'f32
    glowOpacity = 0.40374755859375'f32
    color = color(0.76, 0.68, 0.94)

  Edge = object
    start: Vec2
    finish: Vec2
    slope: float32

  Shard = object
    points: seq[Vec2]
    edges: seq[Edge]
    mask: Image
    corner: Vec2
    size: Vec2
    pivot: Vec2
    inward: Vec2
    turn: float32

  Spring = object
    value: float32
    velocity: float32

  FrameRate = object
    value: int
    frames: int
    elapsed: float32

  PosterText = object
    label = "IMPRESSIVE / UI for"
    firstLine = "UI for apps"
    secondLine = "UI for games"

  PieceSettings = object
    color = color(1, 1, 1)
    opacity = 1'f32
    size: float32
    position: Vec2
    rotation: float32
    slant: float32
    stretch = vec2(1, 1)
    shadow = ShadowSettings(geometry: EffectGeometry(softness: 8, offset: vec2(0, 5)), opacity: 0.7)
    inset = ShadowSettings(geometry: EffectGeometry(softness: 3, offset: vec2(0, 2)), opacity: 0.5)

  LetteringSettings = object
    label: string
    piece = PieceSettings(color: color(0.98, 0.94, 0.84), size: 52)

  Settings = object
    blur = 15.12158203125'f32
    lift = 1.5'f32
    tint = 0.201568603515625'f32
    inset: InsetSettings
    shadow = ShadowSettings(geometry: EffectGeometry(softness: 21.982421875, offset: vec2(-7.83984375, 13)))
    hoverShadow = ShadowSettings(
      geometry: EffectGeometry(softness: 43.966796875, offset: vec2(-8.06640625, 29)),
      opacity: 1
    )
    border: BorderSettings
    motion: Motion
    waves: WaveSettings
    text: PosterText
    brand = PieceSettings(
      color: color(0.98, 0.94, 0.84), size: 23, position: vec2(46, 38),
      shadow: ShadowSettings(opacity: 0), inset: ShadowSettings(opacity: 0)
    )
    firstHeadline = PieceSettings(
      color: color(0.98, 0.94, 0.84), size: 78, position: vec2(48, 138), stretch: vec2(1.35, 1),
      shadow: ShadowSettings(opacity: 0), inset: ShadowSettings(opacity: 0)
    )
    secondHeadline = PieceSettings(
      color: color(0.98, 0.94, 0.84), size: 78, position: vec2(48, 214), stretch: vec2(1.35, 1),
      shadow: ShadowSettings(opacity: 0), inset: ShadowSettings(opacity: 0)
    )
    brandLogoSize = 22'f32
    leftLettering = LetteringSettings(
      label: "GLOSSY",
      piece: PieceSettings(
        color: color(0.98, 0.94, 0.84), opacity: 0, size: 96,
        position: vec2(47.454833984375, 83.6181640625), rotation: -58.480224609375,
        shadow: ShadowSettings(geometry: EffectGeometry(offset: vec2(0, 0.45703125)), opacity: 0),
        inset: ShadowSettings(
          geometry: EffectGeometry(softness: 4.330078125, offset: vec2(0, 2)),
          opacity: 0.838836669921875,
          color: color(0.50588238, 0.34509805, 0.51372552)
        )
      )
    )
    rightLettering = LetteringSettings(
      label: "EFFECTS",
      piece: PieceSettings(
        color: color(0.98, 0.94, 0.84), opacity: 0, size: 96,
        position: vec2(-93.1243896484375, 75.0274658203125), rotation: 47.208251953125,
        shadow: ShadowSettings(geometry: EffectGeometry(offset: vec2(0, 5)), opacity: 0),
        inset: ShadowSettings(
          geometry: EffectGeometry(softness: 4.341796875, offset: vec2(0, 2)),
          opacity: 0.835235595703125,
          color: color(0.50588238, 0.34509805, 0.51372552)
        )
      )
    )
    crown = PieceSettings(
      color: color(1, 1, 1), opacity: 0, size: 180.855712890625,
      position: vec2(-14.3585205078125, 0),
      shadow: ShadowSettings(geometry: EffectGeometry(offset: vec2(0, 5)), opacity: 0),
      inset: ShadowSettings(
        geometry: EffectGeometry(softness: 17.501953125, offset: vec2(0, 2)),
        opacity: 0.84063720703125,
        color: color(0.50653797, 0.34623834, 0.51575696)
      )
    )

  InsetTarget = object
    image: Image
    framebuffer: GLuint
    texture: GLuint

  InsetPainter = ref object
    renderer: GlRenderer
    ui: Ui
    targets: seq[InsetTarget]
    geometry: EffectGeometry

  PiecePickers = object
    color: ColorPickerState
    shadow: ColorPickerState
    inset: ColorPickerState

  PanelState = object
    scroll: Vec2
    brandOpen: bool
    firstHeadlineOpen: bool
    secondHeadlineOpen: bool
    wavesOpen: bool
    glassOpen = true
    insetOpen = true
    shadowOpen: bool
    hoverShadowOpen: bool
    shadowPicker: ColorPickerState
    hoverShadowPicker: ColorPickerState
    brandPickers: PiecePickers
    firstHeadlinePickers: PiecePickers
    secondHeadlinePickers: PiecePickers

let
  sans = font(fontData, 12, 14, 16, 18, 64)
  display = font(displayData, 18, 23, 78, 96, 160)
  mono = font(monoData, 42)
  nimCrown = png(crownData)
  nimLogo = png(logoData)
  navy = color(0.025, 0.055, 0.105)
  cream = color(0.98, 0.94, 0.84)
  cyan = color(0.10, 0.88, 0.95)
  glassEdge = color(0.76, 0.68, 0.94)
  gridColor = color(0.94, 0.91, 0.83, 0.70)
  panelColor = color(0.035, 0.065, 0.11, 0.97)
  trackColor = color(0.62, 0.70, 0.79, 0.30)
  mutedColor = color(0.62, 0.71, 0.79)

let theme = newTheme([
  rule(pane, [
    overlap true,
    alignSelf Align.start,
    overflow clip,
    background navy
  ]),
  rule(artwork, [
    overlap true,
    alignSelf Align.start,
    clickThrough true
  ]),
  rule(facet, [
    overlap true,
    alignSelf Align.start,
    clickThrough true,
    transformOrigin(0, 0)
  ]),
  rule(headline, [
    overlap true,
    alignSelf Align.start,
    clickThrough true,
    font display,
    textColor cream
  ]),
  rule(frameCounter, [
    overlap true,
    alignSelf Align.start,
    clickThrough true,
    font mono,
    textColor cream
  ]),
  rule(panel, [
    overlap true,
    alignSelf Align.start,
    direction Direction.column,
    width 358,
    padding 16,
    gap 12,
    radius 10,
    border 1,
    borderColor color(0.40, 0.55, 0.68, 0.55),
    background panelColor,
    contentShadow(vec2(0, 8), 24, color(0, 0, 0, 0.25))
  ]),
  rule(caption, [
    font sans,
    fontSize 16,
    textColor cream
  ]),
  rule(controlRow, [
    gap 10,
    align Align.center
  ]),
  rule(field, [
    font sans,
    fontSize 14,
    width 94,
    textColor cream
  ]),
  rule(amount, [
    font sans,
    fontSize 12,
    width 38,
    textColor mutedColor
  ]),
  rule(sliderClass, [
    width 142,
    height 18
  ]),
  rule(widgetTrackClass, [
    height 3,
    radius 2,
    background trackColor
  ]),
  rule(widgetTrackClass > widgetFillClass, [
    radius 2,
    background cream
  ]),
  rule(sliderClass > widgetKnobClass, [
    width 14,
    height 14,
    radius 7,
    background cream
  ]),
  rule(buttonClass, [
    font sans,
    fontSize 14,
    textColor cream,
    padding(6, 10),
    radius 4,
    hover [
      background color(0.63, 0.92, 0.98, 0.12)
    ],
    focus [
      outline 1,
      outlineColor glassEdge
    ]
  ]),
  rule(sectionList, [
    direction Direction.column,
    gap 8
  ]),
  rule(collapsingHeaderClass, [
    gap 8
  ]),
  rule(collapsingBarClass, [
    padding(6, 4),
    gap 8,
    radius 4,
    background color(0.63, 0.92, 0.98, 0.06)
  ]),
  rule(collapsingBarClass > widgetLabelClass, [
    font sans,
    fontSize 14,
    textColor cream
  ]),
  rule(collapsingBodyClass, [
    padding(0, 4, 8, 4),
    gap 10
  ]),
  rule(scrollbarClass and widgetVerticalClass, [
    width 5
  ]),
  rule(scrollbarClass > widgetThumbClass, [
    radius 3,
    background trackColor
  ]),
  rule(colorButtonClass, [
    width 38,
    height 18,
    radius 4
  ]),
  rule(colorButtonClass > colorSwatchClass, [
    radius 4
  ]),
  rule(popupClass > colorPickerClass, [
    padding 12,
    radius 8,
    background panelColor
  ]),
  rule(colorChannelValueClass, [
    font sans,
    fontSize 12,
    textColor cream
  ]),
  rule(colorHexClass, [
    font sans,
    fontSize 12,
    padding(4, 6),
    radius 4,
    textColor cream,
    background trackColor
  ]),
  rule(textInputClass, [
    width 300,
    font sans,
    fontSize 14,
    textColor cream,
    padding(6, 8),
    radius 4,
    border 1,
    borderColor color(0.40, 0.55, 0.68, 0.55),
    background trackColor,
    focus [
      borderColor glassEdge
    ]
  ])
])


proc newView(size: Vec2; motion = Motion(); elapsed = 0'f32; waves = WaveSettings()): View =
  let stretch = max(size, vec2(1, 1)) / designSize
  View(
    size: size, stretch: stretch, scale: min(stretch.x, stretch.y), motion: motion,
    wavePhase: (elapsed * waves.speed + waves.phase.toRadians) mod (2 * PI.float32), waves: waves
  )


proc polygonEdges(points: openArray[Vec2]): seq[Edge] =
  for index, point in points:
    let finish = points[(index + 1) mod points.len]
    let direction = finish - point
    let slope = if direction.y == 0: 0'f32 else: direction.x / direction.y
    result.add Edge(start: point, finish: finish, slope: slope)


proc crossesRow(edge: Edge; height: float32): bool =
  (edge.start.y > height) != (edge.finish.y > height)


proc intersection(edge: Edge; height: float32): float32 =
  edge.start.x + (height - edge.start.y) * edge.slope


proc pointInside(edges: openArray[Edge]; point: Vec2): bool =
  for edge in edges:
    if edge.crossesRow(point.y) and point.x < edge.intersection(point.y):
      result = not result


proc rowIntersections(edges: openArray[Edge]; height: float32): seq[float32] =
  for edge in edges:
    if edge.crossesRow(height):
      result.add edge.intersection(height)

  result.sort()


proc alphaPixel(coverage: float32): ColorRGBA =
  ColorRGBA(r: 255, g: 255, b: 255, a: uint8(round(clamp(coverage, 0'f32, 1'f32) * 255)))


proc fillSpan(coverage: var seq[float32]; left, right: float32) =
  let first = max(floor(left).int, 0)
  let finish = min(ceil(right).int, coverage.len)

  for column in first ..< finish:
    let overlap = min(right, column.float32 + 1) - max(left, column.float32)
    coverage[column] += max(overlap, 0) / maskSamples.float32


proc sampleRow(shard: Shard; height: float32; coverage: var seq[float32]) =
  let intersections = shard.edges.rowIntersections(height)

  for span in 0 ..< intersections.len div 2:
    let left = intersections[span * 2] - shard.corner.x
    let right = intersections[span * 2 + 1] - shard.corner.x
    coverage.fillSpan(left, right)


proc faceRow(shard: Shard; row, width: int; pixels: var seq[ColorRGBA]) =
  var coverage = newSeq[float32](width)

  for sample in 0 ..< maskSamples:
    let height = shard.corner.y + row.float32 + (sample.float32 + 0.5) / maskSamples.float32
    shard.sampleRow(height, coverage)

  for column in 0 ..< width:
    pixels[row * width + column] = alphaPixel(coverage[column])


proc newMask(shard: Shard): Image =
  let width = shard.size.x.int
  let height = shard.size.y.int
  let count = width * height
  var pixels = newSeq[ColorRGBA](count)

  for row in 0 ..< height:
    shard.faceRow(row, width, pixels)

  image(width, height, pixels)


proc newShard(points: openArray[Vec2]; index: int): Shard =
  var low = points[0]
  var high = points[0]

  for point in points:
    low = min(low, point)
    high = max(high, point)
    result.pivot += point / points.len.float32

  result.points = @points
  result.edges = polygonEdges(points)
  result.corner = floor(low) - vec2(maskPadding, maskPadding)
  result.size = ceil(high - result.corner) + vec2(maskPadding, maskPadding)
  result.inward = normalize(impact - result.pivot)
  result.turn = if index mod 2 == 0: 1'f32 else: -1'f32
  result.mask = result.newMask


proc newShards(): seq[Shard] =
  let polygons = [
    @[
      vec2(340, -240), vec2(792, -240), vec2(806, -18), vec2(847, 200),
      vec2(841, 251), vec2(860, 410), vec2(807, 378), vec2(646, 152), vec2(579, 94)
    ],
    @[
      vec2(1300, -240), vec2(1720, -240), vec2(1544, 42), vec2(1437, 118),
      vec2(1188, 294), vec2(1166, 299), vec2(987, 416), vec2(1023, 319),
      vec2(1141, 103), vec2(1168, 23)
    ],
    @[
      vec2(1730, 156), vec2(1730, 354), vec2(1508, 382), vec2(1282, 432),
      vec2(1251, 426), vec2(1034, 469), vec2(1139, 405), vec2(1407, 291)
    ],
    @[
      vec2(1730, 830), vec2(1730, 1190), vec2(1378, 1190), vec2(1239, 949),
      vec2(1181, 887), vec2(1089, 674), vec2(1005, 579), vec2(1088, 600),
      vec2(1305, 695), vec2(1372, 702)
    ],
    @[
      vec2(1008, 1190), vec2(680, 1190), vec2(739, 925), vec2(779, 825),
      vec2(825, 607), vec2(844, 650), vec2(864, 798), vec2(906, 879), vec2(938, 1036)
    ],
    @[
      vec2(245, 1190), vec2(-290, 1190), vec2(-290, 1055), vec2(172, 820),
      vec2(246, 805), vec2(536, 653), vec2(735, 551), vec2(669, 641),
      vec2(481, 856), vec2(447, 914)
    ],
    @[
      vec2(-290, 260), vec2(128, 343), vec2(191, 375), vec2(443, 427),
      vec2(476, 445), vec2(684, 479), vec2(585, 507), vec2(302, 535),
      vec2(244, 553), vec2(-290, 598)
    ]
  ]

  for index, points in polygons:
    result.add newShard(points, index)


proc newInsetTarget(size: Vec2): InsetTarget =
  let width = ceil(size.x).int
  let height = ceil(size.y).int
  result.image = nativeImage(width, height, flipped = true)
  var previous: GLint
  glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, addr previous)
  defer: glBindFramebuffer(GL_DRAW_FRAMEBUFFER, previous.GLuint)
  glGenTextures(1, addr result.texture)
  glBindTexture(GL_TEXTURE_2D, result.texture)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
  var channels = [GL_ONE.GLint, GL_ONE.GLint, GL_ONE.GLint, GL_RED.GLint]
  glTexParameteriv(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_RGBA, addr channels[0])
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, width.GLsizei, height.GLsizei,
    0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glGenFramebuffers(1, addr result.framebuffer)
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, result.framebuffer)
  glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, result.texture, 0)

  if glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE:
    glDeleteFramebuffers(1, addr result.framebuffer)
    glDeleteTextures(1, addr result.texture)
    raise newException(IOError, "Failed to create the inset framebuffer")


proc paintInset(painter: InsetPainter; shard: Shard; target: InsetTarget; geometry: EffectGeometry) =
  let drawing = painter.ui.frame(@[], shard.size, 1):
    painter.ui.layer([], [
      width shard.size.x,
      height shard.size.y,
      innerContentShadow(geometry.offset, geometry.softness, color(1, 1, 1))
    ]):
      painter.ui.image(shard.mask, [], [
        width shard.size.x,
        height shard.size.y,
        fit Fit.fill,
        tint color(0, 0, 0)
      ])

  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, target.framebuffer)
  glViewport(0, 0, target.image.width.GLsizei, target.image.height.GLsizei)
  glDisable(GL_SCISSOR_TEST)
  glClearColor(0, 0, 0, 0)
  glClear(GL_COLOR_BUFFER_BIT)
  painter.renderer.draw(drawing, ivec2(target.image.width.int32, target.image.height.int32))


proc update(painter: InsetPainter; shards: openArray[Shard]; geometry: EffectGeometry) =
  var framebuffer: GLint
  var viewport: array[4, GLint]
  var clearColor: array[4, GLfloat]
  glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, addr framebuffer)
  glGetIntegerv(GL_VIEWPORT, addr viewport[0])
  glGetFloatv(GL_COLOR_CLEAR_VALUE, addr clearColor[0])
  defer:
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, framebuffer.GLuint)
    glViewport(viewport[0], viewport[1], viewport[2], viewport[3])
    glClearColor(clearColor[0], clearColor[1], clearColor[2], clearColor[3])

  for index, shard in shards:
    painter.paintInset(shard, painter.targets[index], geometry)

  painter.geometry = geometry


proc newInsetPainter(shards: openArray[Shard]; geometry: EffectGeometry): InsetPainter =
  let renderer = newGlRenderer()
  var masks: seq[Image]

  for shard in shards:
    masks.add shard.mask

  let atlas = newAtlas([], masks, systemFonts = false, maxSize = renderer.maxTextureSize)
  result = InsetPainter(renderer: renderer, ui: newImpressive(atlas))

  for shard in shards:
    result.targets.add newInsetTarget(shard.size)

  result.update(shards, geometry)


proc attach(painter: InsetPainter; atlas: Atlas) =
  for target in painter.targets:
    atlas.attach(target.image, target.texture.uint64, animated = false)


proc release(painter: InsetPainter) =
  for target in painter.targets.mitems:
    glDeleteFramebuffers(1, addr target.framebuffer)
    glDeleteTextures(1, addr target.texture)

  painter.targets.setLen(0)


proc advance(spring: var Spring; target, delta: float32; speed = springSpeed) =
  let offset = spring.value - target
  let momentum = (spring.velocity + offset * speed) * delta
  let decay = exp(-speed * delta)
  spring.value = target + (offset + momentum) * decay
  spring.velocity = (spring.velocity - momentum * speed) * decay

  if abs(spring.value - target) < settled and abs(spring.velocity) < settled:
    spring = Spring(value: target)


proc advance(rate: var FrameRate; delta: float32) =
  rate.frames += 1
  rate.elapsed += delta

  if rate.elapsed >= rateInterval:
    let framesPerSecond = rate.frames.float32 / rate.elapsed
    rate = FrameRate(value: framesPerSecond.round.int)


proc placement(shard: Shard; view: View; lift: float32): Mat3 =
  let pivot = shard.pivot * view.stretch
  let localPivot = (shard.pivot - shard.corner) * view.stretch
  let travel = shard.inward * view.motion.travel * lift * view.scale
  let tilt = vec2(1 + 0.012 * lift, 1 - view.motion.tilt * lift)
  let rotation = shard.turn * view.motion.rotation.toRadians * lift
  translate(pivot + travel) * rotate(rotation) * scale(tilt) * translate(-localPivot)


proc localPoint(shard: Shard; view: View; lift: float32; point: Vec2): Vec2 =
  let local = inverse(shard.placement(view, lift)) * vec3(point.x, point.y, 1)
  local.xy / view.stretch + shard.corner


proc byLift(springs: openArray[Spring]): seq[int] =
  var entries: seq[(float32, int)]

  for index, spring in springs:
    entries.add (max(spring.value - settled, 0), index)

  for entry in entries.sorted:
    result.add entry[1]


proc shardAt(shards: openArray[Shard]; springs: openArray[Spring]; view: View; point: Vec2): int =
  let order = springs.byLift

  for position in countdown(order.high, 0):
    let index = order[position]
    let local = shards[index].localPoint(view, springs[index].value, point)

    if shards[index].edges.pointInside(local):
      return index

  noShard


proc pointAnchor(point: Vec2): Anchor =
  anchor(vec2(0, 0), point)


proc segment(ui: var Ui; start, finish: Vec2; color: Color; width: float32) =
  ui.line([
    knot(pointAnchor(start)),
    knot(pointAnchor(finish))
  ], [
    clickThrough true,
    stroke color,
    strokeWidth width
  ])


proc grid(ui: var Ui; view: View) =
  for column in 0 .. gridColumns:
    let across = gridCorner.x + column.float32 * gridStep
    let start = vec2(across, gridCorner.y) * view.stretch
    let finish = vec2(across, gridCorner.y + gridRows * gridStep) * view.stretch

    ui.keyed(column):
      ui.segment(start, finish, gridColor, view.scale)

  for row in 0 .. gridRows:
    let down = gridCorner.y + row.float32 * gridStep
    let start = vec2(gridCorner.x, down) * view.stretch
    let finish = vec2(gridCorner.x + gridColumns * gridStep, down) * view.stretch

    ui.keyed(row + gridColumns + 1):
      ui.segment(start, finish, gridColor, view.scale)


proc coloredShapes(ui: var Ui; view: View) =
  let circlePosition = vec2(870, 300) * view.stretch - vec2(220, 220) * view.scale
  let diameter = 440 * view.scale
  ui.box([artwork], [
    margin(circlePosition.y, 0, 0, circlePosition.x),
    width diameter,
    height diameter,
    radius diameter / 2,
    background color(1, 0.76, 0.08)
  ]):
    discard

  let rectanglePosition = vec2(1015, 395) * view.stretch
  let rectangleSize = vec2(395, 365) * view.stretch
  ui.box([artwork], [
    margin(rectanglePosition.y, 0, 0, rectanglePosition.x),
    width rectangleSize.x,
    height rectangleSize.y,
    background color(1, 0.36, 0.30)
  ]):
    discard


proc waveKnots(view: View; offset: float32): seq[Knot] =
  let direction = vec2(cos(view.waves.rotation.toRadians), sin(view.waves.rotation.toRadians))
  let normal = vec2(-direction.y, direction.x)
  let frequency = 2 * PI.float32 / view.waves.wavelength

  for index in 0 .. 64:
    let distance = (index.float32 - 32) * waveStep
    let parameter = distance * frequency + view.wavePhase
    let displacement = offset + sin(parameter) * view.waves.amplitude
    let point = (view.waves.position + direction * distance + normal * displacement) * view.stretch
    let tangent = (direction + normal * (cos(parameter) * view.waves.amplitude * frequency)) * view.stretch
    let handle = tangent * (waveStep / 3)
    result.add knot(pointAnchor(point), before = pointAnchor(point - handle), after = pointAnchor(point + handle))


proc wave(ui: var Ui; view: View; offset: float32) =
  ui.line(view.waveKnots(offset), [
    clickThrough true,
    stroke cyan,
    strokeWidth view.waves.width * view.scale
  ])


proc faded(shade: Color; opacity: float32): Color =
  color(shade.r, shade.g, shade.b, opacity)


proc fillColor(settings: PieceSettings): Color =
  settings.color.faded(settings.opacity)


proc effects(settings: PieceSettings; view: View): seq[Property] =
  let shadow = settings.shadow
  let inset = settings.inset
  @[
    contentShadow(
      shadow.geometry.offset * view.scale,
      shadow.geometry.softness * view.scale,
      shadow.color.faded(shadow.opacity)
    ),
    innerContentShadow(
      inset.geometry.offset * view.scale,
      inset.geometry.softness * view.scale,
      inset.color.faded(inset.opacity)
    )
  ]


proc turned(settings: PieceSettings): Mat3 =
  let slanted = mat3(
    1, 0, 0,
    -tan(settings.slant.toRadians), 1, 0,
    0, 0, 1
  )
  rotate(-settings.rotation.toRadians) * slanted * scale(settings.stretch)


proc posterHeadline(ui: var Ui; view: View; label: string; settings: PieceSettings) =
  let corner = settings.position * view.stretch
  ui.layer([facet], settings.effects(view) & @[
    margin(corner.y, 0, 0, corner.x),
    width pieceExtent * view.scale,
    height 220 * view.scale,
    transform(settings.turned)
  ]):
    ui.text(label, [headline], [fontSize settings.size * view.scale, textColor settings.fillColor])


proc posterBrand(ui: var Ui; view: View; settings: Settings) =
  let brand = settings.brand
  let corner = brand.position * view.stretch
  let logoHeight = settings.brandLogoSize * view.scale
  let logoWidth = logoHeight * nimLogo.width.float32 / nimLogo.height.float32
  let parts = settings.text.label.split('/', maxsplit = 1)
  ui.layer([facet], brand.effects(view) & @[
    margin(corner.y, 0, 0, corner.x),
    gap 8 * view.scale,
    align Align.center,
    transform(brand.turned)
  ]):
    ui.text(parts[0].strip, [caption], [
      font display,
      fontSize brand.size * view.scale,
      textColor brand.fillColor
    ])

    if parts.len > 1:
      ui.text("/ " & parts[1].strip, [caption], [
        fontSize brand.size * (18'f32 / 23) * view.scale,
        textColor brand.fillColor
      ])

    ui.image(nimLogo, [], [
      width logoWidth,
      height logoHeight,
      fit Fit.contain,
      clickThrough true,
      tint color(1, 1, 1, brand.opacity)
    ])


proc poster(ui: var Ui; view: View; settings: Settings) =
  ui.keyed("grid"):
    ui.grid(view)

  ui.coloredShapes(view)

  for index in 0 ..< view.waves.count:
    ui.keyed(index):
      ui.wave(view, (index.float32 - (view.waves.count - 1) / 2) * view.waves.spacing)

  ui.posterBrand(view, settings)
  ui.keyed("firstHeadline"):
    ui.posterHeadline(view, settings.text.firstLine, settings.firstHeadline)

  ui.keyed("secondHeadline"):
    ui.posterHeadline(view, settings.text.secondLine, settings.secondHeadline)


proc placed(shard: Shard; view: View; lift: float32): seq[Property] =
  let size = shard.size * view.stretch
  @[
    width size.x,
    height size.y,
    transform(shard.placement(view, lift))
  ]


proc frost(ui: var Ui; shard: Shard; view: View; settings: Settings; lift: float32) =
  let displacement = shard.inward * lift * 12 * view.scale
  let blur = settings.blur * view.scale * (1 - min(lift, 1) * 0.35)
  ui.layer([facet], shard.placed(view, lift) & @[
    backdropBlur(blur, displacement),
    backdropMask(shard.mask)
  ]):
    discard


proc outlineKnots(shard: Shard; view: View): seq[Knot] =
  for point in shard.points:
    result.add knot(pointAnchor((point - shard.corner) * view.stretch))

  result.add result[0]


proc surfaceImage(ui: var Ui; image: Image; size: Vec2; color: Color) =
  ui.image(image, [artwork], [
    width size.x,
    height size.y,
    fit Fit.fill,
    tint color
  ])


proc shardShadow(settings: Settings; view: View; lift: float32): Property =
  let raised = min(lift, 1)
  let restingColor = settings.shadow.color
  let raisedColor = settings.hoverShadow.color
  let offset = mix(settings.shadow.geometry.offset, settings.hoverShadow.geometry.offset, raised) * view.stretch
  let softness = mix(settings.shadow.geometry.softness, settings.hoverShadow.geometry.softness, raised) * view.scale
  let shadowColor = color(
    mix(restingColor.r, raisedColor.r, raised),
    mix(restingColor.g, raisedColor.g, raised),
    mix(restingColor.b, raisedColor.b, raised),
    mix(settings.shadow.opacity, settings.hoverShadow.opacity, raised)
  )
  contentShadow(offset, softness, shadowColor)


proc insetTint(settings: Settings; lift: float32): Color =
  let shade = if settings.inset.matchBorder: settings.border.color else: settings.inset.color
  let opacity = min(settings.inset.opacity * (1 + min(lift, 1) * 0.265), 1)
  color(shade.r, shade.g, shade.b, opacity)


template piece(ui: var Ui; shard: Shard; view: View; home: Vec2; settings: PieceSettings; body: untyped) =
  let extent = vec2(pieceExtent, pieceExtent) * view.scale
  let corner = (home + settings.position - shard.corner) * view.stretch - extent / 2
  ui.layer([artwork], settings.effects(view) & @[
    margin(corner.y, 0, 0, corner.x),
    width extent.x,
    height extent.y
  ]):
    ui.layer([], [
      width extent.x,
      height extent.y,
      align Align.center,
      justify Justify.center,
      clickThrough true,
      transform(settings.turned)
    ]):
      body


proc lettering(ui: var Ui; shard: Shard; view: View; home: Vec2; settings: LetteringSettings) =
  ui.piece(shard, view, home, settings.piece):
    ui.text(settings.label, [caption], [
      font display,
      fontSize settings.piece.size * view.scale,
      textColor settings.piece.fillColor
    ])


proc crown(ui: var Ui; shard: Shard; view: View; home: Vec2; settings: PieceSettings) =
  let length = settings.size * view.scale
  ui.piece(shard, view, home, settings):
    ui.image(nimCrown, [], [
      width length,
      height length * nimCrown.height.float32 / nimCrown.width.float32,
      fit Fit.contain,
      clickThrough true,
      tint settings.fillColor
    ])


proc pieceOn(ui: var Ui; index: int; shard: Shard; view: View; settings: Settings) =
  case index
  of leftShard: ui.lettering(shard, view, vec2(690, 66), settings.leftLettering)
  of rightShard: ui.lettering(shard, view, vec2(1290, 96), settings.rightLettering)
  of crownShard: ui.crown(shard, view, vec2(1300, 790), settings.crown)
  else: discard


proc glass(ui: var Ui; index: int; shard: Shard; inset: Image; view: View; settings: Settings; lift: float32) =
  let size = shard.size * view.stretch
  let shine = min(lift, 1)
  let knots = shard.outlineKnots(view)
  let border = settings.border.color
  let borderOpacity = min(settings.border.opacity * (1 + shine * 0.14), 1)
  let glowOpacity = min(settings.border.glowOpacity * (1 + shine * 0.45), 1)
  ui.layer([facet], shard.placed(view, lift) & @[settings.shardShadow(view, lift)]):
    ui.surfaceImage(shard.mask, size, color(0.62, 0.50, 0.82, settings.tint * 0.35 + shine * 0.025))
    ui.surfaceImage(inset, size, settings.insetTint(lift))
    ui.line(knots, [
      clickThrough true,
      stroke color(border.r, border.g, border.b, glowOpacity),
      strokeWidth settings.border.glowWidth * (1 + shine / 3) * view.scale
    ])
    ui.line(knots, [
      clickThrough true,
      stroke color(border.r, border.g, border.b, borderOpacity),
      strokeWidth settings.border.width * view.scale
    ])
    ui.pieceOn(index, shard, view, settings)


proc shatteredGlass(
  ui: var Ui; shards: openArray[Shard]; painter: InsetPainter; springs: var seq[Spring];
  view: View; settings: Settings; delta: float32
) =
  let target = shards.shardAt(springs, view, ui.mousePosition)
  let order = springs.byLift
  let surface = ui.box([pane], [width view.size.x, height view.size.y]):
    ui.poster(view, settings)

    ui.keyed("frosts"):
      for index in order:
        ui.keyed(index):
          ui.frost(shards[index], view, settings, springs[index].value)

    ui.keyed("glass"):
      for index in order:
        ui.keyed(index):
          ui.glass(index, shards[index], painter.targets[index].image, view, settings, springs[index].value)

  for index in 0 ..< springs.len:
    let active = index == target and (surface.hovered or surface.pressed)
    let held = if surface.pressed: 0.6'f32 else: 1'f32
    let targetLift = if active: settings.lift * held else: 0'f32
    springs[index].advance(targetLift, delta, settings.motion.speed)


proc valueSlider(ui: var Ui; name: string; value: var float32; low, high: float32; decimals = 0) =
  ui.keyed(name):
    ui.box([controlRow]):
      ui.text(name, [field])
      ui.slider(value, low, high)
      let text = value.formatFloat(ffDecimal, decimals).strip(leading = false, chars = {'.'})
      ui.text(text, [amount])


proc colorRow(ui: var Ui; name: string; value: var Color; picker: var ColorPickerState) =
  ui.keyed(name):
    ui.box([controlRow]):
      ui.text(name, [field])
      ui.colorButton(value, picker, alpha = false)


proc insetControls(ui: var Ui; settings: var InsetSettings) =
  ui.valueSlider("Opacity", settings.opacity, 0, 1, 2)
  ui.valueSlider("Softness", settings.geometry.softness, 0, 64, 1)
  ui.valueSlider("Offset X", settings.geometry.offset.x, -64, 64)
  ui.valueSlider("Offset Y", settings.geometry.offset.y, -64, 64)


proc shadowControls(ui: var Ui; settings: var ShadowSettings; picker: var ColorPickerState) =
  ui.valueSlider("Opacity", settings.opacity, 0, 1, 2)
  ui.valueSlider("Softness", settings.geometry.softness, 0, 64, 1)
  ui.valueSlider("Offset X", settings.geometry.offset.x, -64, 64)
  ui.valueSlider("Offset Y", settings.geometry.offset.y, -64, 64)
  ui.colorRow("Color", settings.color, picker)


proc controlSections(ui: var Ui; settings: var Settings; state: var PanelState) =
  ui.collapsingHeader(state.glassOpen, "Glass"):
    ui.valueSlider("Blur", settings.blur, 0, 48)
    ui.valueSlider("Tint", settings.tint, 0, 1, 2)

  ui.collapsingHeader(state.insetOpen, "Inset"):
    ui.insetControls(settings.inset)

  ui.collapsingHeader(state.shadowOpen, "Drop shadow"):
    ui.shadowControls(settings.shadow, state.shadowPicker)

  ui.collapsingHeader(state.hoverShadowOpen, "Hover shadow"):
    ui.shadowControls(settings.hoverShadow, state.hoverShadowPicker)


proc toJsonHook(value: Vec2): JsonNode =
  %*{"x": value.x, "y": value.y}


proc outputSettings(ui: var Ui; settings: Settings) =
  if ui.button("Output settings", [], [grow 1]).clicked:
    let text = settings.toJson.pretty
    ui.clipboardText = text
    echo text


proc controlPanel(ui: var Ui; view: View; settings: var Settings; state: var PanelState) =
  let top = view.size.y * 0.40
  ui.layer([panel], [margin(top, 0, 0, 24), height view.size.y - top - 24]):
    ui.text("GLASS / MATERIAL", [caption])
    ui.scrollBox(state.scroll, [], [height auto, grow 1, shrink 1, horizontalOverflow clip]):
      ui.box([sectionList]):
        ui.controlSections(settings, state)

    ui.box([controlRow]):
      if ui.button("Reset all", [], [grow 1]).clicked:
        settings = Settings()

      ui.outputSettings(settings)


proc frameRateLabel(ui: var Ui; view: View; rate: FrameRate) =
  let corner = vec2(48, 298) * view.stretch
  ui.text($rate.value & " FPS", [frameCounter], [
    margin(corner.y, 0, 0, corner.x),
    fontSize 42 * view.scale
  ])


proc showcase(ui: var Ui; shards: openArray[Shard]; painter: InsetPainter; springs: var seq[Spring];
    settings: var Settings; state: var PanelState; size: Vec2; delta: float32; elapsed = 0'f32;
    rate = FrameRate()) =
  let view = newView(size, settings.motion, elapsed, settings.waves)
  ui.shatteredGlass(shards, painter, springs, view, settings, delta)
  ui.frameRateLabel(view, rate)
  ui.controlPanel(view, settings, state)


proc images(shards: openArray[Shard]): seq[Image] =
  result.add nimCrown
  result.add nimLogo

  for shard in shards:
    result.add shard.mask


proc run() =
  if not init():
    quit "Failed to initialize GLFW"

  windowHint(CONTEXT_VERSION_MAJOR, 3)
  windowHint(CONTEXT_VERSION_MINOR, 3)
  windowHint(OPENGL_PROFILE, OPENGL_CORE_PROFILE)
  windowHint(OPENGL_FORWARD_COMPAT, TRUE)
  let window = createWindow(1280, 800, "Impressive / Fractured poster", nil, nil)

  if window == nil:
    terminate()
    quit "Failed to create the OpenGL window"

  window.setWindowSizeLimits(960, 600, DONT_CARE, DONT_CARE)
  window.makeContextCurrent()
  swapInterval(1)
  loadExtensions()
  let renderer = newGlRenderer()
  var settings = Settings()
  let shards = newShards()
  let painter = newInsetPainter(shards, settings.inset.geometry)
  let atlas = newAtlas([sans, display, mono], shards.images, maxSize = renderer.maxTextureSize)
  painter.attach(atlas)
  var ui = newImpressive(atlas, theme)
  ui.clipboard = window.clipboard
  var springs = newSeq[Spring](shards.len)
  var state = PanelState()
  var rate = FrameRate()
  let started = getTime()
  var lastFrame = started

  while not window.windowShouldClose():
    let time = getTime()
    let delta = float32(time - lastFrame)
    lastFrame = time
    rate.advance(delta)

    if painter.geometry != settings.inset.geometry:
      painter.update(shards, settings.inset.geometry)
      painter.attach(atlas)

    let drawList = ui.frame(window.events, window.size, window.scale):
      ui.showcase(shards, painter, springs, settings, state, window.size, delta, float32(time - started), rate)

    window.setCursor(ui.mouseCursor)
    glClearColor(navy.r, navy.g, navy.b, 1)
    glClear(GL_COLOR_BUFFER_BIT)
    renderer.draw(drawList, window.framebufferSize)
    window.swapBuffers()
    waitEventsTimeout(0.001)

    if window.getKey(KEY_ESCAPE) == PRESS:
      window.setWindowShouldClose(true)

  painter.release()
  window.destroyWindow()
  terminate()


when isMainModule:
  run()


{.pop.}
