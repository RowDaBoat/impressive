{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

when not defined(features.impressive.opengl):
  {.error: "impressive/renderers/gl needs the opengl feature".}

import std/sets
import std/tables
import opengl
import vmath
import ../drawlist
import ../shaders
import ../transform

type
  Target = object
    framebuffer: GLuint
    texture: GLuint
    coverage: GLuint
    size: IVec2
    needed: IVec2
    oversizedDraws: int

  Surface = object
    framebuffer: GLuint
    texture: GLuint
    coverage: GLuint
    origin: IVec2
    size: IVec2
    opacity: float32
    matrix: Mat3
    bounds: ClipRect
    deviation: float32
    shadow: LayerShadow
    innerShadow: LayerShadow
    feather: Feather

  BackdropSource = object
    origin: IVec2
    size: IVec2
    factor: int

  Glass = object
    key: uint64
    command: int
    region: ClipRect
    below: Target

  Retained = object
    key: uint64
    first, last: int
    steady: bool
    picture: Target

  DownsampleUniforms = object
    surface, source, surfaceSize, factor: GLint

  BlurUniforms = object
    image, size, direction, deviation: GLint

  BackdropUniforms = object
    matrix, region, size, origin, viewport: GLint
    image, imageSize, source, factor, offset, radii, opacity, erase: GLint
    mask, masked, maskFlipped: GLint

  ContentShadowUniforms = object
    image, mask, imageSize, source, factor, offset, color, inner: GLint

  FeatherUniforms = object
    viewport, origin, featherPosition, featherSize, featherRadii, featherWidths: GLint

  FeatheredProgram = object
    program: GLuint
    uniforms: FeatherUniforms

  DepthUniforms = object
    viewport, origin, depthMap, hasDepth, flipped, areaPosition, areaSize: GLint

  OpenRun = object
    columns: Slice[int]
    top: int

  GlRenderer* = ref object
    cache: Target
    tiles: seq[uint64]
    tileColumns: int
    tileRows: int
    dirty: ClipRect
    restricted: bool
    frame: uint64
    program: GLuint
    viewport: GLint
    origin: GLint
    atlas: GLint
    curveProgram: GLuint
    curveViewport: GLint
    curveOrigin: GLint
    curvePieces: GLint
    shadowProgram: GLuint
    shadowViewport: GLint
    shadowOrigin: GLint
    gradientProgram: GLuint
    gradientViewport: GLint
    gradientOrigin: GLint
    dashedBorderProgram: GLuint
    dashedBorderViewport: GLint
    dashedBorderOrigin: GLint
    layerProgram: GLuint
    layerTexture: GLint
    layerCoverage: GLint
    layerOffset: GLint
    layerOpacity: GLint
    transformProgram: GLuint
    transformTexture: GLint
    transformCoverage: GLint
    transformMatrix: GLint
    transformRegion: GLint
    transformSize: GLint
    transformOrigin: GLint
    transformViewport: GLint
    transformOpacity: GLint
    downsampleProgram: GLuint
    downsampleUniforms: DownsampleUniforms
    blurProgram: GLuint
    blurUniforms: BlurUniforms
    backdropProgram: GLuint
    backdropUniforms: BackdropUniforms
    contentShadowProgram: GLuint
    contentShadowUniforms: ContentShadowUniforms
    featheredPrograms: array[featheredBoxShader .. featheredDashedBorderShader, FeatheredProgram]
    contentFeatherProgram: FeatheredProgram
    gizmoProgram: GLuint
    gizmoUniforms: DepthUniforms
    strokeProgram: GLuint
    strokeUniforms: DepthUniforms
    backdropFeather: FeatherUniforms
    blurTargets: array[2, Target]
    glasses: seq[Glass]
    scene: Target
    targets: seq[Target]
    surfaces: seq[Surface]
    pieceBuffer: GLuint
    pieceTexture: GLuint
    strokeArray: GLuint
    strokeBuffer: GLuint
    strokeElements: GLuint
    blank: GLuint
    textures: Table[uint32, GLuint]
    natives: HashSet[uint32]
    animated: HashSet[uint32]
    retained: seq[Retained]
    retaining: int
    maxTextureSize*: int
    vertexArray: GLuint
    vertexBuffer: GLuint
    elementBuffer: GLuint

const
  targetStep = 256
  oversizedLimit = 120
  tileSize = 64
  dirtyRectLimit = 24
  maskUnit = 2
  largestFactor = 32
  smallestDeviation = 3'f32
  hashMultiplier = 0x9E3779B97F4A7C15'u64
  retainedScreens = 4
  strokeRows = strokeSteps + 2


proc compileShader(kind: GLenum; source: string): GLuint =
  result = glCreateShader(kind)
  let sources = allocCStringArray([source])
  glShaderSource(result, 1, sources, nil)
  deallocCStringArray(sources)
  glCompileShader(result)
  var status: GLint
  glGetShaderiv(result, GL_COMPILE_STATUS, addr status)

  if status == 0:
    var log = newString(1024)
    glGetShaderInfoLog(result, log.len.GLsizei, nil, log.cstring)
    raise newException(CatchableError, "Shader compilation failed: " & $log.cstring)


proc linkProgram(vertex, fragment: GLuint): GLuint =
  result = glCreateProgram()
  glAttachShader(result, vertex)
  glAttachShader(result, fragment)
  glLinkProgram(result)
  var status: GLint
  glGetProgramiv(result, GL_LINK_STATUS, addr status)

  if status == 0:
    var log = newString(1024)
    glGetProgramInfoLog(result, log.len.GLsizei, nil, log.cstring)
    raise newException(CatchableError, "Program link failed: " & $log.cstring)

  glDeleteShader(vertex)
  glDeleteShader(fragment)


proc attribute(index: GLuint; count: GLint; kind: GLenum; normalized: bool; offset: int) =
  glEnableVertexAttribArray(index)
  glVertexAttribPointer(index, count, kind, normalized, sizeof(Vertex).GLsizei, cast[pointer](offset))


proc featherUniforms(program: GLuint): FeatherUniforms =
  for name, location in result.fieldPairs:
    location = glGetUniformLocation(program, name.cstring)


proc featheredProgram(vertex, fragment: string): FeatheredProgram =
  let program = linkProgram(compileShader(GL_VERTEX_SHADER, vertex), compileShader(GL_FRAGMENT_SHADER, fragment))
  FeatheredProgram(program: program, uniforms: program.featherUniforms)


proc loadFeatheredPrograms(renderer: GlRenderer) =
  renderer.featheredPrograms = [
    featheredProgram(boxVertexGlsl, featheredBoxFragmentGlsl),
    featheredProgram(boxVertexGlsl, featheredShadowFragmentGlsl),
    featheredProgram(boxVertexGlsl, featheredGradientFragmentGlsl),
    featheredProgram(boxVertexGlsl, featheredDashedBorderFragmentGlsl)
  ]
  renderer.contentFeatherProgram = featheredProgram(layerVertexGlsl, contentFeatherFragmentGlsl)
  renderer.backdropFeather = renderer.backdropProgram.featherUniforms


proc loadBlurPrograms(renderer: GlRenderer) =
  renderer.downsampleProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, layerVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, downsampleFragmentGlsl)
  )
  renderer.blurProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, layerVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, blurFragmentGlsl)
  )
  renderer.backdropProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, transformVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, backdropFragmentGlsl)
  )

  renderer.contentShadowProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, layerVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, contentShadowFragmentGlsl)
  )

  for name, location in renderer.downsampleUniforms.fieldPairs:
    location = glGetUniformLocation(renderer.downsampleProgram, name.cstring)

  for name, location in renderer.blurUniforms.fieldPairs:
    location = glGetUniformLocation(renderer.blurProgram, name.cstring)

  for name, location in renderer.backdropUniforms.fieldPairs:
    location = glGetUniformLocation(renderer.backdropProgram, name.cstring)

  for name, location in renderer.contentShadowUniforms.fieldPairs:
    location = glGetUniformLocation(renderer.contentShadowProgram, name.cstring)


proc depthUniforms(program: GLuint): DepthUniforms =
  for name, location in result.fieldPairs:
    location = glGetUniformLocation(program, name.cstring)


proc loadGizmoProgram(renderer: GlRenderer) =
  renderer.gizmoProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, boxVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, gizmoFragmentGlsl)
  )
  renderer.gizmoUniforms = renderer.gizmoProgram.depthUniforms


proc strokeIndices(): seq[uint32] =
  for row in 0'u32 ..< strokeRows:
    let base = row * 2
    result.add [base, base + 1, base + 3, base, base + 3, base + 2]


proc loadBlank(renderer: GlRenderer) =
  var pixel = [255'u8, 255, 255, 255]
  glGenTextures(1, addr renderer.blank)
  glBindTexture(GL_TEXTURE_2D, renderer.blank)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST.GLint)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, addr pixel[0])


proc loadStrokes(renderer: GlRenderer) =
  let indices = strokeIndices()
  renderer.strokeProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, strokeVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, strokeFragmentGlsl)
  )
  renderer.strokeUniforms = renderer.strokeProgram.depthUniforms
  glGenVertexArrays(1, addr renderer.strokeArray)
  glGenBuffers(1, addr renderer.strokeBuffer)
  glGenBuffers(1, addr renderer.strokeElements)
  glBindVertexArray(renderer.strokeArray)
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, renderer.strokeElements)
  glBufferData(GL_ELEMENT_ARRAY_BUFFER, indices.len * sizeof(uint32), addr indices[0], GL_STATIC_DRAW)
  glBindVertexArray(0)


proc newGlRenderer*(): GlRenderer =
  result = GlRenderer()
  result.program = linkProgram(
    compileShader(GL_VERTEX_SHADER, boxVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, boxFragmentGlsl)
  )
  var maxTextureSize: GLint
  glGetIntegerv(GL_MAX_TEXTURE_SIZE, addr maxTextureSize)
  result.maxTextureSize = maxTextureSize.int
  result.viewport = glGetUniformLocation(result.program, "viewport")
  result.origin = glGetUniformLocation(result.program, "origin")
  result.atlas = glGetUniformLocation(result.program, "atlas")
  result.curveProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, boxVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, curveFragmentGlsl)
  )
  result.curveViewport = glGetUniformLocation(result.curveProgram, "viewport")
  result.curveOrigin = glGetUniformLocation(result.curveProgram, "origin")
  result.curvePieces = glGetUniformLocation(result.curveProgram, "pieces")
  result.shadowProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, boxVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, shadowFragmentGlsl)
  )
  result.shadowViewport = glGetUniformLocation(result.shadowProgram, "viewport")
  result.shadowOrigin = glGetUniformLocation(result.shadowProgram, "origin")
  result.gradientProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, boxVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, gradientFragmentGlsl)
  )
  result.gradientViewport = glGetUniformLocation(result.gradientProgram, "viewport")
  result.gradientOrigin = glGetUniformLocation(result.gradientProgram, "origin")
  result.dashedBorderProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, boxVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, dashedBorderFragmentGlsl)
  )
  result.dashedBorderViewport = glGetUniformLocation(result.dashedBorderProgram, "viewport")
  result.dashedBorderOrigin = glGetUniformLocation(result.dashedBorderProgram, "origin")
  result.layerProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, layerVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, layerFragmentGlsl)
  )
  result.layerTexture = glGetUniformLocation(result.layerProgram, "layer")
  result.layerCoverage = glGetUniformLocation(result.layerProgram, "coverage")
  result.layerOffset = glGetUniformLocation(result.layerProgram, "offset")
  result.layerOpacity = glGetUniformLocation(result.layerProgram, "opacity")
  result.transformProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, transformVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, transformFragmentGlsl)
  )
  result.transformTexture = glGetUniformLocation(result.transformProgram, "layer")
  result.transformCoverage = glGetUniformLocation(result.transformProgram, "coverage")
  result.transformMatrix = glGetUniformLocation(result.transformProgram, "matrix")
  result.transformRegion = glGetUniformLocation(result.transformProgram, "region")
  result.transformSize = glGetUniformLocation(result.transformProgram, "size")
  result.transformOrigin = glGetUniformLocation(result.transformProgram, "origin")
  result.transformViewport = glGetUniformLocation(result.transformProgram, "viewport")
  result.transformOpacity = glGetUniformLocation(result.transformProgram, "opacity")
  result.loadBlurPrograms()
  result.loadFeatheredPrograms()
  result.loadGizmoProgram()
  result.loadStrokes()
  result.loadBlank()
  glGenBuffers(1, addr result.pieceBuffer)
  glGenTextures(1, addr result.pieceTexture)
  glGenVertexArrays(1, addr result.vertexArray)
  glGenBuffers(1, addr result.vertexBuffer)
  glGenBuffers(1, addr result.elementBuffer)
  glBindVertexArray(result.vertexArray)
  glBindBuffer(GL_ARRAY_BUFFER, result.vertexBuffer)
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, result.elementBuffer)
  attribute(0, 2, cGL_FLOAT, false, offsetOf(Vertex, position))
  attribute(1, 2, cGL_FLOAT, false, offsetOf(Vertex, uv))
  attribute(2, 4, GL_UNSIGNED_BYTE, true, offsetOf(Vertex, color))
  attribute(3, 2, cGL_FLOAT, false, offsetOf(Vertex, local))
  attribute(4, 2, cGL_FLOAT, false, offsetOf(Vertex, size))
  attribute(5, 4, cGL_FLOAT, false, offsetOf(Vertex, radii))
  attribute(6, 1, cGL_FLOAT, false, offsetOf(Vertex, border))
  attribute(7, 4, cGL_FLOAT, false, offsetOf(Vertex, tile))
  glBindVertexArray(0)


proc bytesPerPixel(format: TextureFormat): int =
  case format
  of alpha: 1
  of rgba: 4


proc uploadRegion(update: TextureUpdate; format: GLenum) =
  let region = update.region
  let offset = (region.y * update.width + region.x) * update.format.bytesPerPixel
  glPixelStorei(GL_UNPACK_ROW_LENGTH, update.width.GLint)
  glTexSubImage2D(
    GL_TEXTURE_2D,
    0,
    region.x.GLint,
    region.y.GLint,
    region.width.GLsizei,
    region.height.GLsizei,
    format,
    GL_UNSIGNED_BYTE,
    addr update.pixels[offset]
  )
  glPixelStorei(GL_UNPACK_ROW_LENGTH, 0)


proc release(renderer: GlRenderer; texture: uint32) =
  if texture notin renderer.textures:
    return

  if texture notin renderer.natives:
    var name = renderer.textures[texture]
    glDeleteTextures(1, addr name)

  renderer.natives.excl texture
  renderer.animated.excl texture
  renderer.textures.del texture


proc attach(renderer: GlRenderer; texture: uint32; handle: uint64; animated: bool) =
  renderer.release(texture)
  renderer.textures[texture] = GLuint(handle)
  renderer.natives.incl texture

  if animated:
    renderer.animated.incl texture


proc update(renderer: GlRenderer; update: TextureUpdate) =
  if update.release:
    renderer.release(update.texture)
    return

  if update.native:
    renderer.attach(update.texture, update.handle, update.animated)
    return

  let allocate = update.allocate or update.texture notin renderer.textures

  if update.texture notin renderer.textures:
    var texture: GLuint
    glGenTextures(1, addr texture)
    glBindTexture(GL_TEXTURE_2D, texture)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR.GLint)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE.GLint)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
    renderer.textures[update.texture] = texture

  glBindTexture(GL_TEXTURE_2D, renderer.textures[update.texture])
  glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
  let format = if update.format == alpha: GL_RED else: GL_RGBA

  if not allocate:
    update.uploadRegion(format)
    return

  case update.format
  of alpha:
    var swizzle = [GL_ONE.GLint, GL_ONE.GLint, GL_ONE.GLint, GL_RED.GLint]
    glTexParameteriv(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_RGBA, addr swizzle[0])
    glTexImage2D(
      GL_TEXTURE_2D,
      0,
      GL_R8.GLint,
      update.width.GLsizei,
      update.height.GLsizei,
      0,
      GL_RED,
      GL_UNSIGNED_BYTE,
      update.pixels
    )
  of rgba:
    glTexImage2D(
      GL_TEXTURE_2D,
      0,
      GL_RGBA8.GLint,
      update.width.GLsizei,
      update.height.GLsizei,
      0,
      GL_RGBA,
      GL_UNSIGNED_BYTE,
      update.pixels
    )


proc uploadPieces(renderer: GlRenderer; drawList: DrawList) =
  if drawList.pieces.len == 0:
    return

  glBindBuffer(GL_TEXTURE_BUFFER, renderer.pieceBuffer)
  glBufferData(GL_TEXTURE_BUFFER, drawList.pieces.len * sizeof(Vec4), addr drawList.pieces[0], GL_STREAM_DRAW)
  glActiveTexture(GL_TEXTURE1)
  glBindTexture(GL_TEXTURE_BUFFER, renderer.pieceTexture)
  glTexBuffer(GL_TEXTURE_BUFFER, GL_RGBA32F, renderer.pieceBuffer)
  glBindBuffer(GL_TEXTURE_BUFFER, 0)


proc uploadStrokes(renderer: GlRenderer; drawList: DrawList) =
  if drawList.strokes.len == 0:
    return

  glBindBuffer(GL_ARRAY_BUFFER, renderer.strokeBuffer)
  glBufferData(GL_ARRAY_BUFFER, drawList.strokes.len * sizeof(Stroke), addr drawList.strokes[0], GL_STREAM_DRAW)


proc useStraightBlending() =
  glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA)


proc newTarget(size: IVec2): Target =
  result.size = size
  glGenTextures(1, addr result.texture)
  glBindTexture(GL_TEXTURE_2D, result.texture)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x, size.y, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glGenFramebuffers(1, addr result.framebuffer)
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, result.framebuffer)
  glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, result.texture, 0)


proc release(target: var Target) =
  glDeleteFramebuffers(1, addr target.framebuffer)
  glDeleteTextures(1, addr target.texture)
  glDeleteTextures(1, addr target.coverage)
  target = Target()


proc retainCoverage(target: var Target) =
  if target.coverage != 0:
    return

  glGenTextures(1, addr target.coverage)
  glBindTexture(GL_TEXTURE_2D, target.coverage)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, target.size.x, target.size.y,
    0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, target.framebuffer)
  glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT1, GL_TEXTURE_2D, target.coverage, 0)


proc stepped(length: int32): int32 =
  (length + targetStep - 1) div targetStep * targetStep


proc covering(a, b: IVec2): IVec2 =
  ivec2(max(a.x, b.x), max(a.y, b.y))


proc fit(target: var Target; size: IVec2) =
  target.needed = target.needed.covering(size)

  if size.x <= target.size.x and size.y <= target.size.y:
    return

  let grown = target.size.covering(ivec2(size.x.stepped, size.y.stepped))
  let needed = target.needed
  target.release()
  target = newTarget(grown)
  target.needed = needed


proc settle(target: var Target) =
  let needed = target.needed.x.stepped.int * target.needed.y.stepped.int
  let oversized = target.size.x.int * target.size.y.int > needed * 4
  target.needed = ivec2(0, 0)
  target.oversizedDraws = if oversized: target.oversizedDraws + 1 else: 0

  if target.oversizedDraws > oversizedLimit:
    target.release()


proc useSurface(uniforms: FeatherUniforms; surface: Surface) =
  glUniform2f(uniforms.viewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
  glUniform2f(uniforms.origin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)


proc useFeather(uniforms: FeatherUniforms; feather: Feather) =
  let area = feather.area
  let radii = feather.radii
  let widths = feather.widths
  glUniform2f(uniforms.featherPosition, area.position.x, area.position.y)
  glUniform2f(uniforms.featherSize, area.size.x, area.size.y)
  glUniform4f(uniforms.featherRadii, radii.x, radii.y, radii.z, radii.w)
  glUniform4f(uniforms.featherWidths, widths.x, widths.y, widths.z, widths.w)


proc useProgram(renderer: GlRenderer; shader: ShaderKind) =
  let surface = renderer.surfaces[^1]

  case shader
  of boxShader:
    glUseProgram(renderer.program)
    glUniform2f(renderer.viewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
    glUniform2f(renderer.origin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
    glUniform1i(renderer.atlas, 0)
  of curveShader:
    glUseProgram(renderer.curveProgram)
    glUniform2f(renderer.curveViewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
    glUniform2f(renderer.curveOrigin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
    glUniform1i(renderer.curvePieces, 1)
  of shadowShader:
    glUseProgram(renderer.shadowProgram)
    glUniform2f(renderer.shadowViewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
    glUniform2f(renderer.shadowOrigin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
  of gradientShader:
    glUseProgram(renderer.gradientProgram)
    glUniform2f(renderer.gradientViewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
    glUniform2f(renderer.gradientOrigin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
  of dashedBorderShader:
    glUseProgram(renderer.dashedBorderProgram)
    glUniform2f(renderer.dashedBorderViewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
    glUniform2f(renderer.dashedBorderOrigin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
  of featheredBoxShader .. featheredDashedBorderShader:
    glUseProgram(renderer.featheredPrograms[shader].program)
    renderer.featheredPrograms[shader].uniforms.useSurface(surface)


proc within(clip: ClipRect; surface: Surface): tuple[corner, size: IVec2] =
  let low = floor(clip.position).ivec2 - surface.origin
  let high = ceil(clip.position + clip.size).ivec2 - surface.origin
  (ivec2(low.x, surface.size.y - high.y), high - low)


proc visible(renderer: GlRenderer; clip: ClipRect): ClipRect =
  if renderer.restricted and renderer.surfaces.len == 1:
    return clip.intersect(renderer.dirty)

  clip


proc scissor(renderer: GlRenderer; clip: ClipRect) =
  let area = renderer.visible(clip).within(renderer.surfaces[^1])
  glScissor(area.corner.x, area.corner.y, area.size.x, area.size.y)


proc bindSurface(renderer: GlRenderer) =
  let surface = renderer.surfaces[^1]
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, surface.framebuffer)
  glViewport(0, 0, surface.size.x, surface.size.y)

  if surface.texture != 0:
    var buffers = [GL_COLOR_ATTACHMENT0, GL_COLOR_ATTACHMENT1]
    let count = if surface.coverage != 0: 2 else: 1
    glDrawBuffers(count.GLsizei, addr buffers[0])


proc fillOnly(renderer: GlRenderer) =
  if renderer.surfaces[^1].texture != 0:
    glDrawBuffer(GL_COLOR_ATTACHMENT0)


proc useCoverage(texture: GLuint) =
  glActiveTexture(GLenum(GL_TEXTURE0.int + maskUnit))
  glBindTexture(GL_TEXTURE_2D, texture)
  glActiveTexture(GL_TEXTURE0)


proc newSurface(target: Target): Surface =
  Surface(framebuffer: target.framebuffer, texture: target.texture, size: target.size)


proc hostSurface(framebufferSize: IVec2): Surface =
  var framebuffer: GLint
  glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, addr framebuffer)
  Surface(framebuffer: framebuffer.GLuint, size: framebufferSize)


proc beginLayer(renderer: GlRenderer; command: Command) =
  let depth = renderer.surfaces.high
  let size = command.region.size.ivec2

  if renderer.targets.len <= depth:
    renderer.targets.add Target()

  renderer.targets[depth].fit(size)
  let masked = renderer.surfaces[^1].coverage != 0 or command.shadow.color.a > 0 or
    command.innerShadow.color.a > 0

  if masked:
    renderer.targets[depth].retainCoverage()

  renderer.surfaces.add Surface(
    framebuffer: renderer.targets[depth].framebuffer,
    texture: renderer.targets[depth].texture,
    coverage: (if masked: renderer.targets[depth].coverage else: 0),
    origin: command.region.position.ivec2,
    size: size,
    opacity: command.opacity,
    matrix: command.matrix,
    bounds: command.bounds,
    deviation: command.deviation,
    shadow: command.shadow,
    innerShadow: command.innerShadow,
    feather: command.contentFeather
  )
  renderer.bindSurface()
  renderer.scissor(command.region)
  var transparent = [0'f32, 0, 0, 0]
  glClearBufferfv(GL_COLOR, 0, addr transparent[0])

  if masked:
    glClearBufferfv(GL_COLOR, 1, addr transparent[0])


proc copyLayer(renderer: GlRenderer; layer: Surface) =
  let shift = floor(layer.matrix.shift + 0.5)
  let region = ClipRect(position: layer.origin.vec2 + shift, size: layer.size.vec2)
  let area = region.within(renderer.surfaces[^1])
  renderer.scissor(region.intersect(layer.bounds))
  glUseProgram(renderer.layerProgram)
  glUniform1i(renderer.layerTexture, 0)
  glUniform1i(renderer.layerCoverage, maskUnit)
  glUniform2i(renderer.layerOffset, area.corner.x, area.corner.y)
  glUniform1f(renderer.layerOpacity, layer.opacity)
  glDrawArrays(GL_TRIANGLES, 0, 3)


proc projectLayer(renderer: GlRenderer; layer: Surface) =
  let surface = renderer.surfaces[^1]
  var matrix = layer.matrix
  renderer.scissor(layer.bounds)
  glUseProgram(renderer.transformProgram)
  glUniform1i(renderer.transformTexture, 0)
  glUniform1i(renderer.transformCoverage, maskUnit)
  glUniformMatrix3fv(renderer.transformMatrix, 1, GL_FALSE, cast[ptr GLfloat](addr matrix))
  glUniform2f(renderer.transformRegion, layer.origin.x.GLfloat, layer.origin.y.GLfloat)
  glUniform2f(renderer.transformSize, layer.size.x.GLfloat, layer.size.y.GLfloat)
  glUniform2f(renderer.transformOrigin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
  glUniform2f(renderer.transformViewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
  glUniform1f(renderer.transformOpacity, layer.opacity)
  glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)


proc cover(command: Command): ClipRect =
  let region = command.region
  let extent = command.matrix.extent(region.position, region.position + region.size)

  if not extent.bounded:
    return command.bounds

  let margin = vec2(1, 1)
  ClipRect(position: extent.low - margin, size: extent.high - extent.low + margin * 2).intersect(command.bounds)


proc downsampleFactor(deviation: float32): int =
  result = 1

  while result < largestFactor and deviation >= float32(result * 2) * smallestDeviation:
    result *= 2


proc remainingDeviation(deviation: float32; factor: int): float32 =
  if factor == 1:
    return deviation

  let averaging = float32(factor * factor - 1) / 12
  let magnifying = float32(factor * factor) / 6
  sqrt(deviation * deviation - averaging - magnifying) / float32(factor)


proc backdropSource(surface: Surface; area: ClipRect; deviation, reach: float32): BackdropSource =
  let factor = deviation.downsampleFactor
  let whole = ClipRect(position: surface.origin.vec2, size: surface.size.vec2)
  let read = area.grown(reach).intersect(whole).within(surface)
  let step = float32(factor)
  let low = floor(read.corner.vec2 / step).ivec2
  let high = ceil((read.corner + read.size).vec2 / step).ivec2
  BackdropSource(origin: low * factor.int32, size: high - low, factor: factor)


proc drawOver(target: Target; size: IVec2; texture: GLuint) =
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, target.framebuffer)
  glViewport(0, 0, size.x, size.y)
  glBindTexture(GL_TEXTURE_2D, texture)
  glDrawArrays(GL_TRIANGLES, 0, 3)


proc downsample(renderer: GlRenderer; surface: Surface; source: BackdropSource) =
  let uniforms = renderer.downsampleUniforms
  glUseProgram(renderer.downsampleProgram)
  glUniform1i(uniforms.surface, 0)
  glUniform2f(uniforms.source, source.origin.x.GLfloat, source.origin.y.GLfloat)
  glUniform2f(uniforms.surfaceSize, surface.size.x.GLfloat, surface.size.y.GLfloat)
  glUniform1i(uniforms.factor, source.factor.GLint)
  renderer.blurTargets[0].drawOver(source.size, surface.texture)


proc blurAlong(renderer: GlRenderer; source: BackdropSource; axis, deviation: float32) =
  let uniforms = renderer.blurUniforms
  let first = axis.int
  glUseProgram(renderer.blurProgram)
  glUniform1i(uniforms.image, 0)
  glUniform2f(uniforms.size, source.size.x.GLfloat, source.size.y.GLfloat)
  glUniform2f(uniforms.direction, 1 - axis, axis)
  glUniform1f(uniforms.deviation, deviation)
  renderer.blurTargets[1 - first].drawOver(source.size, renderer.blurTargets[first].texture)


proc prepareBackdrop(renderer: GlRenderer; source: BackdropSource; deviation: float32; texture = 0'u32) =
  let remaining = deviation.remainingDeviation(source.factor)

  for target in renderer.blurTargets.mitems:
    target.fit(source.size)

  glDisable(GL_BLEND)
  glDisable(GL_SCISSOR_TEST)
  var surface = renderer.surfaces[^1]

  if texture != 0:
    surface.texture = texture

  renderer.downsample(surface, source)
  renderer.blurAlong(source, 0, remaining)
  renderer.blurAlong(source, 1, remaining)
  glEnable(GL_SCISSOR_TEST)
  glEnable(GL_BLEND)


proc useMask(renderer: GlRenderer; mask: BackdropMask) =
  let uniforms = renderer.backdropUniforms
  let masked = mask.texture != 0
  glUniform1i(uniforms.masked, GLint(masked))
  glUniform1i(uniforms.mask, if masked: maskUnit else: 0)

  if not masked:
    return

  glUniform1i(uniforms.maskFlipped, GLint(mask.flipped))
  glActiveTexture(GLenum(GL_TEXTURE0.int + maskUnit))
  glBindTexture(GL_TEXTURE_2D, renderer.textures.getOrDefault(mask.texture))
  glActiveTexture(GL_TEXTURE0)


proc showBackdrop(renderer: GlRenderer; command: Command; source: BackdropSource) =
  let surface = renderer.surfaces[^1]
  let uniforms = renderer.backdropUniforms
  let region = command.region
  var matrix = command.matrix
  renderer.bindSurface()
  renderer.fillOnly()
  renderer.scissor(command.cover)
  glBindTexture(GL_TEXTURE_2D, renderer.blurTargets[0].texture)
  glUseProgram(renderer.backdropProgram)
  glUniformMatrix3fv(uniforms.matrix, 1, GL_FALSE, cast[ptr GLfloat](addr matrix))
  glUniform2f(uniforms.region, region.position.x, region.position.y)
  glUniform2f(uniforms.size, region.size.x, region.size.y)
  glUniform2f(uniforms.origin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
  glUniform2f(uniforms.viewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
  glUniform1i(uniforms.image, 0)
  glUniform2f(uniforms.imageSize, source.size.x.GLfloat, source.size.y.GLfloat)
  glUniform2f(uniforms.source, source.origin.x.GLfloat, source.origin.y.GLfloat)
  glUniform1f(uniforms.factor, source.factor.GLfloat)
  glUniform2f(uniforms.offset, command.offset.x, -command.offset.y)
  glUniform4f(uniforms.radii, command.radii.x, command.radii.y, command.radii.z, command.radii.w)
  glUniform1f(uniforms.opacity, command.opacity)
  renderer.useMask(command.mask)
  renderer.backdropFeather.useFeather(command.contentFeather)
  glUniform1i(uniforms.erase, 1)
  glBlendFunc(GL_ZERO, GL_ONE_MINUS_SRC_ALPHA)
  glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)
  glUniform1i(uniforms.erase, 0)
  glBlendFunc(GL_ONE, GL_ONE)
  glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)
  useStraightBlending()


proc blurBackdrop(renderer: GlRenderer; command: Command) =
  let surface = renderer.surfaces[^1]
  let whole = ClipRect(position: surface.origin.vec2, size: surface.size.vec2)
  let area = renderer.visible(command.cover).intersect(whole)

  if area.isEmpty:
    return

  let source = surface.backdropSource(area, command.deviation, command.backdropReach)
  renderer.prepareBackdrop(source, command.deviation)
  renderer.showBackdrop(command, source)
  renderer.bindSurface()


proc blurLayer(renderer: GlRenderer; layer: Surface) =
  let whole = ClipRect(position: layer.origin.vec2, size: layer.size.vec2)
  renderer.blurBackdrop(Command(
    kind: CommandKind.backdropBlur,
    region: whole.grown(2),
    opacity: 1,
    matrix: mat3(),
    bounds: whole,
    deviation: layer.deviation
  ))


proc featherLayer(renderer: GlRenderer; layer: Surface) =
  let uniforms = renderer.contentFeatherProgram.uniforms
  renderer.scissor(ClipRect(position: layer.origin.vec2, size: layer.size.vec2))
  glUseProgram(renderer.contentFeatherProgram.program)
  uniforms.useSurface(layer)
  uniforms.useFeather(layer.feather)
  glBlendFunc(GL_ZERO, GL_SRC_COLOR)
  glDrawArrays(GL_TRIANGLES, 0, 3)
  useStraightBlending()


proc showContentShadow(
  renderer: GlRenderer;
  layer: Surface;
  shadow: LayerShadow;
  source: BackdropSource;
  inner: bool
) =
  let uniforms = renderer.contentShadowUniforms
  renderer.bindSurface()
  renderer.fillOnly()
  renderer.scissor(ClipRect(position: layer.origin.vec2, size: layer.size.vec2))
  glBindTexture(GL_TEXTURE_2D, renderer.blurTargets[0].texture)
  glUseProgram(renderer.contentShadowProgram)
  glUniform1i(uniforms.image, 0)
  glUniform1i(uniforms.mask, maskUnit)
  useCoverage(layer.coverage)
  glUniform2f(uniforms.imageSize, source.size.x.GLfloat, source.size.y.GLfloat)
  glUniform2f(uniforms.source, source.origin.x.GLfloat, source.origin.y.GLfloat)
  glUniform1f(uniforms.factor, source.factor.GLfloat)
  glUniform2f(uniforms.offset, shadow.offset.x, -shadow.offset.y)
  glUniform4f(uniforms.color, shadow.color.r, shadow.color.g, shadow.color.b, shadow.color.a)
  glUniform1i(uniforms.inner, GLint(inner))

  if inner:
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
  else:
    glBlendFunc(GL_ONE_MINUS_DST_ALPHA, GL_ONE)

  glDrawArrays(GL_TRIANGLES, 0, 3)


proc contentShadow(renderer: GlRenderer; layer: Surface; shadow: LayerShadow; inner: bool) =
  if shadow.color.a <= 0:
    return

  let whole = ClipRect(position: layer.origin.vec2, size: layer.size.vec2)
  let source = layer.backdropSource(whole, shadow.deviation, shadow.deviation.blurReach)
  renderer.prepareBackdrop(source, shadow.deviation, layer.coverage)
  renderer.showContentShadow(layer, shadow, source, inner)


proc copyPixels(source: Surface; target: var Target; region: ClipRect) =
  let area = region.within(source)
  let high = area.corner + area.size
  var reading: GLint
  target.fit(area.size)
  glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, addr reading)
  glBindFramebuffer(GL_READ_FRAMEBUFFER, source.framebuffer)
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, target.framebuffer)
  glDisable(GL_SCISSOR_TEST)
  glBlitFramebuffer(
    area.corner.x,
    area.corner.y,
    high.x,
    high.y,
    0,
    0,
    area.size.x,
    area.size.y,
    GL_COLOR_BUFFER_BIT,
    GL_NEAREST.GLenum
  )
  glEnable(GL_SCISSOR_TEST)
  glBindFramebuffer(GL_READ_FRAMEBUFFER, reading.GLuint)


proc showLayer(renderer: GlRenderer; layer: Surface) =
  renderer.bindSurface()
  glBindTexture(GL_TEXTURE_2D, layer.texture)
  useCoverage(if layer.coverage != 0: layer.coverage else: layer.texture)
  glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)

  if layer.matrix.isTranslation:
    renderer.copyLayer(layer)
  else:
    renderer.projectLayer(layer)

  useStraightBlending()


proc retain(renderer: GlRenderer; layer: Surface) =
  if renderer.retaining < 0 or renderer.surfaces.len != 2:
    return

  let whole = ClipRect(position: layer.origin.vec2, size: layer.size.vec2)
  layer.copyPixels(renderer.retained[renderer.retaining].picture, whole)
  renderer.retaining = -1


proc endLayer(renderer: GlRenderer) =
  let layer = renderer.surfaces[^1]

  if layer.deviation > 0:
    renderer.blurLayer(layer)

  if layer.feather.fades:
    renderer.featherLayer(layer)

  renderer.contentShadow(layer, layer.innerShadow, inner = true)
  renderer.contentShadow(layer, layer.shadow, inner = false)
  renderer.retain(layer)
  discard renderer.surfaces.pop()
  renderer.showLayer(layer)


proc drawCommand(renderer: GlRenderer; command: Command) =
  if renderer.visible(command.clip).isEmpty:
    return

  renderer.scissor(command.clip)
  glBindTexture(GL_TEXTURE_2D, renderer.textures.getOrDefault(command.texture, renderer.blank))
  glDrawElements(
    GL_TRIANGLES,
    command.indexCount.GLsizei,
    GL_UNSIGNED_INT,
    cast[pointer](command.indexOffset.int * sizeof(uint32))
  )


proc useDepth(renderer: GlRenderer; uniforms: DepthUniforms; command: Command) =
  let surface = renderer.surfaces[^1]
  let area = command.area
  glUniform2f(uniforms.viewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
  glUniform2f(uniforms.origin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
  glUniform1i(uniforms.depthMap, 0)
  glUniform1i(uniforms.hasDepth, GLint(command.texture in renderer.textures))
  glUniform1i(uniforms.flipped, GLint(command.flipped))
  glUniform2f(uniforms.areaPosition, area.position.x, area.position.y)
  glUniform2f(uniforms.areaSize, area.size.x, area.size.y)


proc drawGizmos(renderer: GlRenderer; command: Command) =
  glUseProgram(renderer.gizmoProgram)
  renderer.useDepth(renderer.gizmoUniforms, command)
  renderer.drawCommand(command)


proc strokeAttribute(index: GLuint; count: GLint; kind: GLenum; normalized: bool; offset: int) =
  glEnableVertexAttribArray(index)
  glVertexAttribPointer(index, count, kind, normalized, sizeof(Stroke).GLsizei, cast[pointer](offset))
  glVertexAttribDivisor(index, 1)


proc useStrokes(renderer: GlRenderer; first: int) =
  let start = first * sizeof(Stroke)
  glBindVertexArray(renderer.strokeArray)
  glBindBuffer(GL_ARRAY_BUFFER, renderer.strokeBuffer)
  strokeAttribute(0, 4, cGL_FLOAT, false, start + offsetOf(Stroke, points))
  strokeAttribute(1, 4, cGL_FLOAT, false, start + offsetOf(Stroke, points) + sizeof(Vec2) * 2)
  strokeAttribute(2, 4, cGL_FLOAT, false, start + offsetOf(Stroke, startSlant))
  strokeAttribute(3, 3, cGL_FLOAT, false, start + offsetOf(Stroke, halfWidth))
  strokeAttribute(4, 4, GL_UNSIGNED_BYTE, true, start + offsetOf(Stroke, color))
  strokeAttribute(5, 2, cGL_FLOAT, false, start + offsetOf(Stroke, depths))


proc drawStrokes(renderer: GlRenderer; command: Command) =
  if renderer.visible(command.clip).isEmpty:
    return

  glUseProgram(renderer.strokeProgram)
  renderer.useDepth(renderer.strokeUniforms, command)
  renderer.scissor(command.clip)
  glBindTexture(GL_TEXTURE_2D, renderer.textures.getOrDefault(command.texture, renderer.blank))
  renderer.useStrokes(command.strokeOffset.int)
  glDrawElementsInstanced(
    GL_TRIANGLES,
    strokeRows * 6,
    GL_UNSIGNED_INT,
    nil,
    command.strokeCount.GLsizei
  )
  glBindVertexArray(renderer.vertexArray)


proc run(renderer: GlRenderer; command: Command; shader: var ShaderKind) =
  case command.kind
  of CommandKind.draw:
    if command.shader != shader:
      shader = command.shader
      renderer.useProgram(shader)

    if shader in featheredShaders:
      renderer.featheredPrograms[shader].uniforms.useFeather(command.feather)

    renderer.drawCommand(command)
  of CommandKind.drawGizmos:
    renderer.drawGizmos(command)
    renderer.useProgram(shader)
  of CommandKind.drawStrokes:
    renderer.drawStrokes(command)
    renderer.useProgram(shader)
  of CommandKind.beginLayer:
    renderer.beginLayer(command)
    renderer.useProgram(shader)
  of CommandKind.endLayer:
    renderer.endLayer()
    renderer.useProgram(shader)
  of CommandKind.backdropBlur:
    renderer.blurBackdrop(command)
    renderer.useProgram(shader)


proc beginDrawing(renderer: GlRenderer; drawList: DrawList) =
  glEnable(GL_BLEND)
  useStraightBlending()
  renderer.uploadPieces(drawList)
  renderer.uploadStrokes(drawList)
  glActiveTexture(GL_TEXTURE0)
  glEnable(GL_SCISSOR_TEST)
  glBindVertexArray(renderer.vertexArray)

  if drawList.indices.len == 0:
    return

  glBindBuffer(GL_ARRAY_BUFFER, renderer.vertexBuffer)
  glBufferData(GL_ARRAY_BUFFER, drawList.vertices.len * sizeof(Vertex), addr drawList.vertices[0], GL_STREAM_DRAW)
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, renderer.elementBuffer)
  glBufferData(GL_ELEMENT_ARRAY_BUFFER, drawList.indices.len * sizeof(uint32), addr drawList.indices[0], GL_STREAM_DRAW)


proc endDrawing(renderer: GlRenderer) =
  for target in renderer.targets.mitems:
    target.settle()

  glDisable(GL_SCISSOR_TEST)
  glBindVertexArray(0)


proc mixed(hashed, word: uint64): uint64 =
  result = (hashed xor word) * hashMultiplier
  result = result xor (result shr 29)


proc hashedBytes(start: pointer; length: int; seed: uint64): uint64 =
  let words = cast[ptr UncheckedArray[uint64]](start)
  let bytes = cast[ptr UncheckedArray[uint8]](start)
  result = seed

  for index in 0 ..< length div 8:
    result = mixed(result, words[index])

  for index in length div 8 * 8 ..< length:
    result = mixed(result, bytes[index])


proc hashed[T](value: T; seed: uint64): uint64 =
  var copy = value
  hashedBytes(addr copy, sizeof(T), seed)


iterator quads(drawList: DrawList; command: Command): int =
  var index = command.indexOffset.int

  while index < int(command.indexOffset + command.indexCount):
    yield drawList.indices[index].int
    index += 6


proc quadHash(renderer: GlRenderer; drawList: DrawList; command: Command; base: int): uint64 =
  var corners: array[4, Vertex]

  for index in 0 ..< corners.len:
    corners[index] = drawList.vertices[base + index]

    if command.shader == curveShader:
      corners[index].radii.x = 0

  result = command.clip.hashed(uint64(command.texture) * 31 + uint64(command.shader.ord))
  result = hashedBytes(addr corners[0], sizeof(corners), result)

  if command.shader in featheredShaders:
    result = command.feather.hashed(result)

  if command.texture in renderer.animated:
    result = mixed(result, renderer.frame)

  if command.shader == curveShader:
    let first = int(drawList.vertices[base].radii.x) * 2
    let count = int(drawList.vertices[base].radii.y) * 2
    result = hashedBytes(addr drawList.pieces[first], count * sizeof(Vec4), result)


proc quadArea(drawList: DrawList; command: Command; base: int): ClipRect =
  let first = drawList.vertices[base].position
  let last = drawList.vertices[base + 2].position
  let low = min(first, last)
  ClipRect(position: low, size: max(first, last) - low).intersect(command.clip)


proc layerEnd(commands: seq[Command]; start: int): int =
  var depth = 0

  for index in start ..< commands.len:
    if commands[index].kind == CommandKind.beginLayer:
      inc depth

    if commands[index].kind == CommandKind.endLayer:
      dec depth

    if depth == 0:
      return index

  commands.high


proc maskHash(renderer: GlRenderer; mask: BackdropMask; seed: uint64): uint64 =
  result = mixed(seed, uint64(mask.texture) * 2 + uint64(mask.flipped))

  if mask.texture in renderer.animated:
    result = mixed(result, renderer.frame)


proc depthHash(renderer: GlRenderer; command: Command; seed: uint64): uint64 =
  result = command.clip.hashed(mixed(seed, uint64(command.texture) * 2 + uint64(command.flipped)))
  result = command.area.hashed(result)

  if command.texture in renderer.animated:
    result = mixed(result, renderer.frame)


proc gizmosHash(renderer: GlRenderer; drawList: DrawList; command: Command; seed: uint64): uint64 =
  let vertices = command.vertexCount.int * sizeof(Vertex)
  hashedBytes(addr drawList.vertices[command.vertexOffset], vertices, renderer.depthHash(command, seed))


proc strokesHash(renderer: GlRenderer; drawList: DrawList; command: Command; seed: uint64): uint64 =
  let bytes = command.strokeCount.int * sizeof(Stroke)
  hashedBytes(addr drawList.strokes[command.strokeOffset], bytes, renderer.depthHash(command, seed))


proc commandHash(renderer: GlRenderer; drawList: DrawList; command: Command; seed: uint64): uint64 =
  result = mixed(seed, uint64(command.kind.ord))

  case command.kind
  of CommandKind.draw:
    for base in drawList.quads(command):
      result = mixed(result, renderer.quadHash(drawList, command, base))
  of CommandKind.drawGizmos:
    result = renderer.gizmosHash(drawList, command, result)
  of CommandKind.drawStrokes:
    result = renderer.strokesHash(drawList, command, result)
  of CommandKind.beginLayer, CommandKind.backdropBlur:
    result = command.region.hashed(result)
    result = command.opacity.hashed(result)
    result = command.matrix.hashed(result)
    result = command.bounds.hashed(result)
    result = command.radii.hashed(result)
    result = command.deviation.hashed(result)
    result = command.offset.hashed(result)
    result = renderer.maskHash(command.mask, result)
    result = command.shadow.hashed(result)
    result = command.innerShadow.hashed(result)
    result = command.contentFeather.hashed(result)
  of CommandKind.endLayer:
    discard


proc layerHash(renderer: GlRenderer; drawList: DrawList; first, last: int): uint64 =
  for index in first .. last:
    result = renderer.commandHash(drawList, drawList.commands[index], result)


proc markTiles(renderer: GlRenderer; tiles: var seq[uint64]; area: ClipRect; hashed: uint64) =
  if area.isEmpty:
    return

  let low = floor(area.position).ivec2
  let high = ceil(area.position + area.size).ivec2 - ivec2(1, 1)
  let columns = renderer.tileColumns

  for row in max(low.y div tileSize, 0) .. min(high.y div tileSize, renderer.tileRows - 1):
    for column in max(low.x div tileSize, 0) .. min(high.x div tileSize, columns - 1):
      tiles[row * columns + column] = mixed(tiles[row * columns + column] * 31, hashed)


proc markStrokes(renderer: GlRenderer; tiles: var seq[uint64]; drawList: DrawList; command: Command) =
  let seed = renderer.depthHash(command, uint64(command.kind.ord))

  for index in command.strokeOffset ..< command.strokeOffset + command.strokeCount:
    let stroke = addr drawList.strokes[index]
    renderer.markTiles(tiles, stroke[].area.intersect(command.clip), hashedBytes(stroke, sizeof(Stroke), seed))


proc hashCommand(renderer: GlRenderer; tiles: var seq[uint64]; drawList: DrawList; index: int): int =
  let command = drawList.commands[index]

  if command.kind == CommandKind.draw:
    for base in drawList.quads(command):
      renderer.markTiles(tiles, drawList.quadArea(command, base), renderer.quadHash(drawList, command, base))

    return index + 1

  if command.kind == CommandKind.drawGizmos:
    renderer.markTiles(tiles, command.painted, renderer.commandHash(drawList, command, 0))
    return index + 1

  if command.kind == CommandKind.drawStrokes:
    renderer.markStrokes(tiles, drawList, command)
    return index + 1

  if command.kind == CommandKind.backdropBlur:
    renderer.markTiles(tiles, command.cover, renderer.commandHash(drawList, command, 0))
    return index + 1

  let last = drawList.commands.layerEnd(index)
  renderer.markTiles(tiles, command.cover, renderer.layerHash(drawList, index, last))
  last + 1


proc tileHashes(renderer: GlRenderer; drawList: DrawList): seq[uint64] =
  result = newSeq[uint64](renderer.tileColumns * renderer.tileRows)
  var index = 0

  while index < drawList.commands.len:
    index = renderer.hashCommand(result, drawList, index)


proc rowRuns(dirty: seq[bool]; row, columns: int): seq[Slice[int]] =
  var start = -1

  for column in 0 .. columns:
    let marked = column < columns and dirty[row * columns + column]

    if marked and start < 0:
      start = column

    if not marked and start >= 0:
      result.add start ..< column
      start = -1


proc tileRect(columns: Slice[int]; top, bottom: int): ClipRect =
  ClipRect(
    position: vec2(float32(columns.a * tileSize), float32(top * tileSize)),
    size: vec2(float32(columns.len * tileSize), float32((bottom - top) * tileSize))
  )


proc topOf(open: seq[OpenRun]; columns: Slice[int]; row: int): int =
  for run in open:
    if run.columns == columns:
      return run.top

  row


proc closeRuns(rects: var seq[ClipRect]; open: seq[OpenRun]; runs: seq[Slice[int]]; row: int) =
  for run in open:
    if run.columns notin runs:
      rects.add tileRect(run.columns, run.top, row)


proc dirtyRects(dirty: seq[bool]; columns, rows: int): seq[ClipRect] =
  var open: seq[OpenRun]

  for row in 0 .. rows:
    let runs = if row < rows: dirty.rowRuns(row, columns) else: @[]
    var continued: seq[OpenRun]
    result.closeRuns(open, runs, row)

    for run in runs:
      continued.add OpenRun(columns: run, top: open.topOf(run, row))

    open = continued


proc reloadsTextures(drawList: DrawList): bool =
  for update in drawList.textureUpdates:
    if update.allocate or update.release or update.native:
      return true


proc fitCache(renderer: GlRenderer; size: IVec2): bool =
  if renderer.cache.size == size:
    return false

  if renderer.cache.framebuffer != 0:
    renderer.cache.release()

  renderer.cache = newTarget(size)
  renderer.tileColumns = (size.x + tileSize - 1) div tileSize
  renderer.tileRows = (size.y + tileSize - 1) div tileSize
  true


proc aligned(area: ClipRect): ClipRect =
  let low = floor(area.position)
  ClipRect(position: low, size: ceil(area.position + area.size) - low)


proc blurRegion(command: Command; whole: ClipRect): ClipRect =
  command.cover.grown(command.backdropReach).aligned.intersect(whole)


proc blurredRegions(drawList: DrawList; whole: ClipRect): seq[ClipRect] =
  var index = 0

  while index < drawList.commands.len:
    let command = drawList.commands[index]

    if command.kind == CommandKind.backdropBlur:
      result.add command.blurRegion(whole)

    index = drawList.commands.layerEnd(index) + 1


proc contains(outer, inner: ClipRect): bool =
  outer.intersect(inner) == inner


proc joined(a, b: ClipRect): ClipRect =
  let low = min(a.position, b.position)
  let high = max(a.position + a.size, b.position + b.size)
  ClipRect(position: low, size: high - low)


proc inset(area: ClipRect; margin: Vec2): ClipRect =
  ClipRect(position: area.position + margin, size: area.size - margin * 2)


proc isPlainFill(drawList: DrawList; base: int): bool =
  let first {.cursor.} = drawList.vertices[base]

  for index in base ..< base + 4:
    let vertex {.cursor.} = drawList.vertices[index]

    if vertex.color.a < 255 or vertex.uv != first.uv or vertex.border != 0:
      return false

  true


proc quadBox(drawList: DrawList; base: int): ClipRect =
  var low = drawList.vertices[base].position
  var high = low

  for index in base + 1 ..< base + 4:
    low = min(low, drawList.vertices[index].position)
    high = max(high, drawList.vertices[index].position)

  ClipRect(position: low, size: high - low)


proc fills(drawList: DrawList; base: int; region: ClipRect): bool =
  if not drawList.isPlainFill(base) or not drawList.quadBox(base).contains(region):
    return false

  let vertex {.cursor.} = drawList.vertices[base]
  let radii = vertex.radii
  let radius = max(max(radii.x, radii.y), max(radii.z, radii.w))
  let box = ClipRect(position: vertex.position - vertex.local, size: vertex.size).inset(vec2(1, 1))
  box.inset(vec2(radius, 0)).contains(region) or box.inset(vec2(0, radius)).contains(region)


proc hides(drawList: DrawList; command: Command; region: ClipRect): bool =
  if command.shader != boxShader or command.texture != atlasTexture or not command.clip.contains(region):
    return false

  for base in drawList.quads(command):
    if drawList.fills(base, region):
      return true


proc isExposed(glasses: seq[Glass]; index: int; region: ClipRect): bool =
  for glass in glasses:
    if glass.command == index and not glass.region.intersect(region).isEmpty:
      return true


proc seesScene(drawList: DrawList; glasses: seq[Glass]; last: int; region: ClipRect): bool =
  var index = 0
  result = true

  while index < last:
    let command = drawList.commands[index]

    if command.kind == CommandKind.draw and drawList.hides(command, region):
      result = false
    elif glasses.isExposed(index, region):
      result = true

    index = drawList.commands.layerEnd(index) + 1


proc uniqueKey(glasses: seq[Glass]; key: uint64): uint64 =
  result = key

  for glass in glasses:
    if glass.key == result:
      result = mixed(result, 1)


proc takeBelow(renderer: GlRenderer; key: uint64): Target =
  for glass in renderer.glasses.mitems:
    if glass.key == key:
      swap(result, glass.below)
      return


proc addGlass(renderer: GlRenderer; glasses: var seq[Glass]; drawList: DrawList; index: int; whole: ClipRect) =
  let command = drawList.commands[index]

  if command.kind != CommandKind.backdropBlur:
    return

  let region = command.blurRegion(whole)

  if region.isEmpty or not drawList.seesScene(glasses, index, region):
    return

  let key = glasses.uniqueKey(renderer.commandHash(drawList, command, 0))
  glasses.add Glass(key: key, command: index, region: region, below: renderer.takeBelow(key))


proc findGlasses(renderer: GlRenderer; drawList: DrawList): seq[ClipRect] =
  let whole = ClipRect(position: vec2(0, 0), size: renderer.cache.size.vec2)
  var glasses: seq[Glass]
  var index = 0

  while index < drawList.commands.len:
    renderer.addGlass(glasses, drawList, index, whole)
    index = drawList.commands.layerEnd(index) + 1

  for glass in renderer.glasses.mitems:
    if glass.below.framebuffer != 0:
      result.add glass.region
      glass.below.release()

  for glass in glasses:
    if glass.below.framebuffer == 0:
      result.add glass.region

  renderer.glasses = glasses


proc absorb(rects: var seq[ClipRect]; region: ClipRect): bool =
  var merged = region
  var kept: seq[ClipRect]

  for area in rects:
    if area.intersect(region).isEmpty:
      kept.add area
    else:
      merged = merged.joined(area)
      result = result or not area.contains(region)

  if result:
    rects = kept & merged


proc coverBlurs(rects: var seq[ClipRect]; regions: seq[ClipRect]) =
  var growing = regions.len > 0

  while growing:
    growing = false

    for region in regions:
      growing = rects.absorb(region) or growing


proc changedRects(
  renderer: GlRenderer;
  drawList: DrawList;
  everything: bool;
  uncovered: seq[ClipRect]
): seq[ClipRect] =
  let tiles = renderer.tileHashes(drawList)
  let whole = ClipRect(position: vec2(0, 0), size: renderer.cache.size.vec2)
  let stale = everything or tiles.len != renderer.tiles.len
  var dirty = newSeq[bool](tiles.len)
  var count = 0

  for index in 0 ..< tiles.len:
    dirty[index] = stale or tiles[index] != renderer.tiles[index]
    count += dirty[index].ord

  renderer.tiles = tiles

  if count == 0 and uncovered.len == 0:
    return

  result = dirtyRects(dirty, renderer.tileColumns, renderer.tileRows) & uncovered

  if stale or result.len > dirtyRectLimit or count * 2 > tiles.len:
    result = @[whole]
    return

  result.coverBlurs(drawList.blurredRegions(whole))


proc clearAlpha(renderer: GlRenderer; region: ClipRect) =
  var transparent = [0'f32, 0, 0, 0]
  renderer.scissor(region)
  glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_TRUE)
  glClearBufferfv(GL_COLOR, 0, addr transparent[0])
  glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE)


proc replayGlass(renderer: GlRenderer; glass: var Glass; command: Command; shader: var ShaderKind) =
  if renderer.visible(glass.region).isEmpty:
    return

  renderer.surfaces[^1].copyPixels(glass.below, glass.region)
  renderer.bindSurface()
  renderer.run(command, shader)
  renderer.clearAlpha(glass.region)


proc contentHash(renderer: GlRenderer; drawList: DrawList; first, last: int): uint64 =
  let layer = drawList.commands[first]
  result = layer.region.hashed(layer.deviation.hashed(0))
  result = layer.shadow.hashed(result)
  result = layer.innerShadow.hashed(result)
  result = layer.contentFeather.hashed(result)

  for index in first + 1 .. last:
    result = renderer.commandHash(drawList, drawList.commands[index], result)


proc hasShadow(command: Command): bool =
  command.kind == CommandKind.beginLayer and (command.shadow.color.a > 0 or command.innerShadow.color.a > 0)


proc castsShadow(drawList: DrawList; first, last: int): bool =
  for index in first .. last:
    if drawList.commands[index].hasShadow:
      return true


proc takeRetained(renderer: GlRenderer; layer: var Retained) =
  for previous in renderer.retained.mitems:
    if previous.key == layer.key:
      layer.steady = true
      swap(layer.picture, previous.picture)
      previous.key = 0
      return


proc retainable(renderer: GlRenderer; drawList: DrawList): seq[Retained] =
  var index = 0
  var room = renderer.cache.size.x.int * renderer.cache.size.y.int * retainedScreens

  while index < drawList.commands.len:
    let last = drawList.commands.layerEnd(index)
    let shadowed = drawList.castsShadow(index, last)

    if shadowed:
      let size = drawList.commands[index].region.size.ivec2
      room -= size.x.stepped.int * size.y.stepped.int

    if shadowed and room >= 0:
      result.add Retained(key: renderer.contentHash(drawList, index, last), first: index, last: last)

    index = last + 1


proc findRetained(renderer: GlRenderer; drawList: DrawList; everything: bool) =
  var layers = renderer.retainable(drawList)

  if not everything:
    for layer in layers.mitems:
      renderer.takeRetained(layer)

  for previous in renderer.retained.mitems:
    if previous.picture.framebuffer != 0:
      previous.picture.release()

  renderer.retained = layers


proc retainedAt(renderer: GlRenderer; index: int): int =
  for position, layer in renderer.retained:
    if layer.first == index:
      return position

  -1


proc showRetained(renderer: GlRenderer; layer: Retained; command: Command) =
  renderer.showLayer(Surface(
    texture: layer.picture.texture,
    origin: command.region.position.ivec2,
    size: command.region.size.ivec2,
    opacity: command.opacity,
    matrix: command.matrix,
    bounds: command.bounds
  ))


proc glassAt(renderer: GlRenderer; index: int): int =
  for position, glass in renderer.glasses:
    if glass.command == index:
      return position

  -1


proc replayCommand(renderer: GlRenderer; drawList: DrawList; index: int; shader: var ShaderKind): int =
  let command = drawList.commands[index]
  let rooted = renderer.surfaces.len == 1

  if command.kind == CommandKind.beginLayer and rooted and command.cover.intersect(renderer.dirty).isEmpty:
    return drawList.commands.layerEnd(index) + 1

  let retained = if rooted: renderer.retainedAt(index) else: -1

  if retained >= 0 and renderer.retained[retained].picture.framebuffer != 0:
    renderer.showRetained(renderer.retained[retained], command)
    renderer.useProgram(shader)
    return renderer.retained[retained].last + 1

  if retained >= 0 and renderer.retained[retained].steady:
    renderer.retaining = retained

  let glass = if rooted: renderer.glassAt(index) else: -1

  if glass >= 0:
    renderer.replayGlass(renderer.glasses[glass], command, shader)
    return index + 1

  renderer.run(command, shader)
  index + 1


proc replay(renderer: GlRenderer; drawList: DrawList; area: ClipRect) =
  var transparent = [0'f32, 0, 0, 0]
  var shader = boxShader
  var index = 0
  renderer.dirty = area
  renderer.scissor(area)
  glClearBufferfv(GL_COLOR, 0, addr transparent[0])
  renderer.useProgram(shader)

  while index < drawList.commands.len:
    index = renderer.replayCommand(drawList, index, shader)


proc redraw(renderer: GlRenderer; drawList: DrawList; rects: seq[ClipRect]) =
  if rects.len == 0:
    return

  renderer.surfaces = @[newSurface(renderer.cache)]
  renderer.bindSurface()
  renderer.beginDrawing(drawList)
  renderer.restricted = true

  for area in rects:
    renderer.replay(drawList, area)

  renderer.restricted = false
  renderer.endDrawing()


proc showCache(renderer: GlRenderer; host: Surface) =
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, host.framebuffer)
  glViewport(0, 0, host.size.x, host.size.y)
  glDisable(GL_SCISSOR_TEST)
  glEnable(GL_BLEND)
  glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
  glActiveTexture(GL_TEXTURE0)
  glBindTexture(GL_TEXTURE_2D, renderer.cache.texture)
  glUseProgram(renderer.layerProgram)
  glUniform1i(renderer.layerTexture, 0)
  glUniform2i(renderer.layerOffset, 0, 0)
  glUniform1f(renderer.layerOpacity, 1)
  glBindVertexArray(renderer.vertexArray)
  glDrawArrays(GL_TRIANGLES, 0, 3)
  glBindVertexArray(0)
  useStraightBlending()


proc stamp(renderer: GlRenderer; texture: GLuint; region: ClipRect) =
  let area = region.within(renderer.surfaces[^1])
  renderer.scissor(region)
  glBindTexture(GL_TEXTURE_2D, texture)
  glUseProgram(renderer.layerProgram)
  glUniform1i(renderer.layerTexture, 0)
  glUniform2i(renderer.layerOffset, area.corner.x, area.corner.y)
  glUniform1f(renderer.layerOpacity, 1)
  glDrawArrays(GL_TRIANGLES, 0, 3)


proc blurScene(renderer: GlRenderer; glass: Glass; command: Command) =
  renderer.bindSurface()
  glBlendFuncSeparate(GL_ZERO, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
  renderer.stamp(glass.below.texture, glass.region)
  renderer.blurBackdrop(command)


proc glassArea(renderer: GlRenderer): ClipRect =
  result = renderer.glasses[0].region

  for glass in renderer.glasses:
    result = result.joined(glass.region)


proc showScene(renderer: GlRenderer; drawList: DrawList; host: Surface) =
  if renderer.glasses.len == 0:
    return

  let area = renderer.glassArea
  host.copyPixels(renderer.scene, area)
  renderer.surfaces = @[Surface(
    framebuffer: renderer.scene.framebuffer,
    texture: renderer.scene.texture,
    origin: area.position.ivec2,
    size: area.size.ivec2
  )]
  glEnable(GL_BLEND)
  glActiveTexture(GL_TEXTURE0)
  glBindVertexArray(renderer.vertexArray)

  for glass in renderer.glasses:
    renderer.blurScene(glass, drawList.commands[glass.command])

  renderer.surfaces = @[host]
  renderer.bindSurface()
  glDisable(GL_BLEND)
  renderer.stamp(renderer.scene.texture, area)


proc settleBlurs(renderer: GlRenderer) =
  renderer.scene.settle()

  for target in renderer.blurTargets.mitems:
    target.settle()


proc draw*(renderer: GlRenderer; drawList: DrawList; framebufferSize: IVec2) =
  for update in drawList.textureUpdates:
    renderer.update(update)

  let host = hostSurface(framebufferSize)
  let resized = renderer.fitCache(framebufferSize)
  inc renderer.frame
  let uncovered = renderer.findGlasses(drawList)
  let everything = resized or drawList.reloadsTextures
  renderer.findRetained(drawList, everything)
  renderer.retaining = -1
  renderer.redraw(drawList, renderer.changedRects(drawList, everything, uncovered))
  renderer.showScene(drawList, host)
  renderer.showCache(host)
  renderer.settleBlurs()


{.pop.}
