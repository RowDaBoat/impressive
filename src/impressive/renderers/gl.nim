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
    size: IVec2
    needed: IVec2
    oversizedDraws: int

  Surface = object
    framebuffer: GLuint
    origin: IVec2
    size: IVec2
    opacity: float32
    matrix: Mat3
    bounds: ClipRect

  GlRenderer* = ref object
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
    layerProgram: GLuint
    layerTexture: GLint
    layerOffset: GLint
    layerOpacity: GLint
    transformProgram: GLuint
    transformTexture: GLint
    transformMatrix: GLint
    transformRegion: GLint
    transformSize: GLint
    transformOrigin: GLint
    transformViewport: GLint
    transformOpacity: GLint
    targets: seq[Target]
    surfaces: seq[Surface]
    pieceBuffer: GLuint
    pieceTexture: GLuint
    textures: Table[uint32, GLuint]
    natives: HashSet[uint32]
    maxTextureSize*: int
    vertexArray: GLuint
    vertexBuffer: GLuint
    elementBuffer: GLuint

const
  targetStep = 256
  oversizedLimit = 120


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
  result.layerProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, layerVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, layerFragmentGlsl)
  )
  result.layerTexture = glGetUniformLocation(result.layerProgram, "layer")
  result.layerOffset = glGetUniformLocation(result.layerProgram, "offset")
  result.layerOpacity = glGetUniformLocation(result.layerProgram, "opacity")
  result.transformProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, transformVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, transformFragmentGlsl)
  )
  result.transformTexture = glGetUniformLocation(result.transformProgram, "layer")
  result.transformMatrix = glGetUniformLocation(result.transformProgram, "matrix")
  result.transformRegion = glGetUniformLocation(result.transformProgram, "region")
  result.transformSize = glGetUniformLocation(result.transformProgram, "size")
  result.transformOrigin = glGetUniformLocation(result.transformProgram, "origin")
  result.transformViewport = glGetUniformLocation(result.transformProgram, "viewport")
  result.transformOpacity = glGetUniformLocation(result.transformProgram, "opacity")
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
  renderer.textures.del texture


proc attach(renderer: GlRenderer; texture: uint32; handle: uint64) =
  renderer.release(texture)
  renderer.textures[texture] = GLuint(handle)
  renderer.natives.incl texture


proc update(renderer: GlRenderer; update: TextureUpdate) =
  if update.release:
    renderer.release(update.texture)
    return

  if update.native:
    renderer.attach(update.texture, update.handle)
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
  target = Target()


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


proc within(clip: ClipRect; surface: Surface): tuple[corner, size: IVec2] =
  let low = floor(clip.position).ivec2 - surface.origin
  let high = ceil(clip.position + clip.size).ivec2 - surface.origin
  (ivec2(low.x, surface.size.y - high.y), high - low)


proc scissor(renderer: GlRenderer; clip: ClipRect) =
  let area = clip.within(renderer.surfaces[^1])
  glScissor(area.corner.x, area.corner.y, area.size.x, area.size.y)


proc bindSurface(renderer: GlRenderer) =
  let surface = renderer.surfaces[^1]
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, surface.framebuffer)
  glViewport(0, 0, surface.size.x, surface.size.y)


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
  renderer.surfaces.add Surface(
    framebuffer: renderer.targets[depth].framebuffer,
    origin: command.region.position.ivec2,
    size: size,
    opacity: command.opacity,
    matrix: command.matrix,
    bounds: command.bounds
  )
  renderer.bindSurface()
  renderer.scissor(command.region)
  var transparent = [0'f32, 0, 0, 0]
  glClearBufferfv(GL_COLOR, 0, addr transparent[0])


proc copyLayer(renderer: GlRenderer; layer: Surface) =
  let shift = floor(layer.matrix.shift + 0.5)
  let region = ClipRect(position: layer.origin.vec2 + shift, size: layer.size.vec2)
  let area = region.within(renderer.surfaces[^1])
  renderer.scissor(region.intersect(layer.bounds))
  glUseProgram(renderer.layerProgram)
  glUniform1i(renderer.layerTexture, 0)
  glUniform2i(renderer.layerOffset, area.corner.x, area.corner.y)
  glUniform1f(renderer.layerOpacity, layer.opacity)
  glDrawArrays(GL_TRIANGLES, 0, 3)


proc projectLayer(renderer: GlRenderer; layer: Surface) =
  let surface = renderer.surfaces[^1]
  var matrix = layer.matrix
  renderer.scissor(layer.bounds)
  glUseProgram(renderer.transformProgram)
  glUniform1i(renderer.transformTexture, 0)
  glUniformMatrix3fv(renderer.transformMatrix, 1, GL_FALSE, cast[ptr GLfloat](addr matrix))
  glUniform2f(renderer.transformRegion, layer.origin.x.GLfloat, layer.origin.y.GLfloat)
  glUniform2f(renderer.transformSize, layer.size.x.GLfloat, layer.size.y.GLfloat)
  glUniform2f(renderer.transformOrigin, surface.origin.x.GLfloat, surface.origin.y.GLfloat)
  glUniform2f(renderer.transformViewport, surface.size.x.GLfloat, surface.size.y.GLfloat)
  glUniform1f(renderer.transformOpacity, layer.opacity)
  glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)


proc endLayer(renderer: GlRenderer) =
  let layer = renderer.surfaces.pop()
  renderer.bindSurface()
  glBindTexture(GL_TEXTURE_2D, renderer.targets[renderer.surfaces.high].texture)
  glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)

  if layer.matrix.isTranslation:
    renderer.copyLayer(layer)
  else:
    renderer.projectLayer(layer)

  useStraightBlending()


proc drawCommand(renderer: GlRenderer; command: Command) =
  renderer.scissor(command.clip)
  glBindTexture(GL_TEXTURE_2D, renderer.textures.getOrDefault(command.texture))
  glDrawElements(
    GL_TRIANGLES,
    command.indexCount.GLsizei,
    GL_UNSIGNED_INT,
    cast[pointer](command.indexOffset.int * sizeof(uint32))
  )


proc run(renderer: GlRenderer; command: Command; shader: var ShaderKind) =
  case command.kind
  of CommandKind.draw:
    if command.shader != shader:
      shader = command.shader
      renderer.useProgram(shader)

    renderer.drawCommand(command)
  of CommandKind.beginLayer:
    renderer.beginLayer(command)
    renderer.useProgram(shader)
  of CommandKind.endLayer:
    renderer.endLayer()
    renderer.useProgram(shader)


proc draw*(renderer: GlRenderer; drawList: DrawList; framebufferSize: IVec2) =
  for update in drawList.textureUpdates:
    renderer.update(update)

  if drawList.indices.len == 0:
    return

  renderer.surfaces = @[hostSurface(framebufferSize)]
  glViewport(0, 0, framebufferSize.x.GLsizei, framebufferSize.y.GLsizei)
  glEnable(GL_BLEND)
  useStraightBlending()
  renderer.uploadPieces(drawList)
  var shader = boxShader
  renderer.useProgram(shader)
  glActiveTexture(GL_TEXTURE0)
  glEnable(GL_SCISSOR_TEST)
  glBindVertexArray(renderer.vertexArray)
  glBindBuffer(GL_ARRAY_BUFFER, renderer.vertexBuffer)
  glBufferData(GL_ARRAY_BUFFER, drawList.vertices.len * sizeof(Vertex), addr drawList.vertices[0], GL_STREAM_DRAW)
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, renderer.elementBuffer)
  glBufferData(GL_ELEMENT_ARRAY_BUFFER, drawList.indices.len * sizeof(uint32), addr drawList.indices[0], GL_STREAM_DRAW)

  for command in drawList.commands:
    renderer.run(command, shader)

  for target in renderer.targets.mitems:
    target.settle()

  glDisable(GL_SCISSOR_TEST)
  glBindVertexArray(0)


{.pop.}
