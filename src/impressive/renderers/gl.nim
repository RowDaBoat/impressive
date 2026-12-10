when not defined(features.impressive.opengl):
  {.error: "impressive/renderers/gl needs the opengl feature".}

import opengl
import vmath
import ../drawlist
import ../shaders

type
  GlRenderer* = object
    program: GLuint
    viewport: GLint
    vao: GLuint
    vbo: GLuint
    ebo: GLuint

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
  result.program = linkProgram(
    compileShader(GL_VERTEX_SHADER, boxVertexGlsl),
    compileShader(GL_FRAGMENT_SHADER, boxFragmentGlsl)
  )
  result.viewport = glGetUniformLocation(result.program, "viewport")
  glGenVertexArrays(1, addr result.vao)
  glGenBuffers(1, addr result.vbo)
  glGenBuffers(1, addr result.ebo)
  glBindVertexArray(result.vao)
  glBindBuffer(GL_ARRAY_BUFFER, result.vbo)
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, result.ebo)
  attribute(0, 2, cGL_FLOAT, false, offsetOf(Vertex, position))
  attribute(1, 2, cGL_FLOAT, false, offsetOf(Vertex, uv))
  attribute(2, 4, GL_UNSIGNED_BYTE, true, offsetOf(Vertex, color))
  attribute(3, 2, cGL_FLOAT, false, offsetOf(Vertex, local))
  attribute(4, 2, cGL_FLOAT, false, offsetOf(Vertex, size))
  attribute(5, 4, cGL_FLOAT, false, offsetOf(Vertex, radii))
  glBindVertexArray(0)

proc draw*(renderer: GlRenderer; drawList: DrawList; framebufferSize: IVec2) =
  if drawList.indices.len == 0:
    return
  glViewport(0, 0, framebufferSize.x.GLsizei, framebufferSize.y.GLsizei)
  glEnable(GL_BLEND)
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
  glUseProgram(renderer.program)
  glUniform2f(renderer.viewport, framebufferSize.x.GLfloat, framebufferSize.y.GLfloat)
  glBindVertexArray(renderer.vao)
  glBindBuffer(GL_ARRAY_BUFFER, renderer.vbo)
  glBufferData(GL_ARRAY_BUFFER, drawList.vertices.len * sizeof(Vertex), addr drawList.vertices[0], GL_STREAM_DRAW)
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, renderer.ebo)
  glBufferData(GL_ELEMENT_ARRAY_BUFFER, drawList.indices.len * sizeof(uint32), addr drawList.indices[0], GL_STREAM_DRAW)
  for command in drawList.commands:
    case command.kind
    of CommandKind.draw:
      glDrawElements(GL_TRIANGLES, command.indexCount.GLsizei, GL_UNSIGNED_INT, cast[pointer](command.indexOffset.int * sizeof(uint32)))
  glBindVertexArray(0)
