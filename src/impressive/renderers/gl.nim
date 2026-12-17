when not defined(features.impressive.opengl):
  {.error: "impressive/renderers/gl needs the opengl feature".}

import std/sets
import std/tables
import opengl
import vmath
import ../drawlist
import ../shaders

type
  GlRenderer* = ref object
    program: GLuint
    viewport: GLint
    atlas: GLint
    curveProgram: GLuint
    curveViewport: GLint
    curvePieces: GLint
    pieceBuffer: GLuint
    pieceTexture: GLuint
    textures: Table[uint32, GLuint]
    natives: HashSet[uint32]
    maxTextureSize*: int
    vertexArray: GLuint
    vertexBuffer: GLuint
    elementBuffer: GLuint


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
  result.atlas = glGetUniformLocation(result.program, "atlas")
  result.curveProgram = linkProgram(
    compileShader(GL_VERTEX_SHADER, boxVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, curveFragmentGlsl)
  )
  result.curveViewport = glGetUniformLocation(result.curveProgram, "viewport")
  result.curvePieces = glGetUniformLocation(result.curveProgram, "pieces")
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


proc useProgram(renderer: GlRenderer; shader: ShaderKind; framebufferSize: IVec2) =
  case shader
  of boxShader:
    glUseProgram(renderer.program)
    glUniform2f(renderer.viewport, framebufferSize.x.GLfloat, framebufferSize.y.GLfloat)
    glUniform1i(renderer.atlas, 0)
  of curveShader:
    glUseProgram(renderer.curveProgram)
    glUniform2f(renderer.curveViewport, framebufferSize.x.GLfloat, framebufferSize.y.GLfloat)
    glUniform1i(renderer.curvePieces, 1)


proc draw*(renderer: GlRenderer; drawList: DrawList; framebufferSize: IVec2) =
  for update in drawList.textureUpdates:
    renderer.update(update)

  if drawList.indices.len == 0:
    return

  glViewport(0, 0, framebufferSize.x.GLsizei, framebufferSize.y.GLsizei)
  glEnable(GL_BLEND)
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
  renderer.uploadPieces(drawList)
  var shader = boxShader
  renderer.useProgram(shader, framebufferSize)
  glActiveTexture(GL_TEXTURE0)
  glEnable(GL_SCISSOR_TEST)
  glBindVertexArray(renderer.vertexArray)
  glBindBuffer(GL_ARRAY_BUFFER, renderer.vertexBuffer)
  glBufferData(GL_ARRAY_BUFFER, drawList.vertices.len * sizeof(Vertex), addr drawList.vertices[0], GL_STREAM_DRAW)
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, renderer.elementBuffer)
  glBufferData(GL_ELEMENT_ARRAY_BUFFER, drawList.indices.len * sizeof(uint32), addr drawList.indices[0], GL_STREAM_DRAW)

  for command in drawList.commands:
    case command.kind
    of CommandKind.draw:
      let low = floor(command.clip.position)
      let high = ceil(command.clip.position + command.clip.size)
      glScissor(
        low.x.GLint,
        (framebufferSize.y.float32 - high.y).GLint,
        (high.x - low.x).GLsizei,
        (high.y - low.y).GLsizei
      )

      if command.shader != shader:
        shader = command.shader
        renderer.useProgram(shader, framebufferSize)

      glBindTexture(GL_TEXTURE_2D, renderer.textures.getOrDefault(command.texture))
      glDrawElements(
        GL_TRIANGLES,
        command.indexCount.GLsizei,
        GL_UNSIGNED_INT,
        cast[pointer](command.indexOffset.int * sizeof(uint32))
      )

  glDisable(GL_SCISSOR_TEST)
  glBindVertexArray(0)
