{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import opengl
import vmath

type
  CubeScene* = object
    color*: GLuint
    depth*: GLuint
    framebuffer: GLuint
    program: GLuint
    vertexArray: GLuint
    matrixLocation: GLint
    modelLocation: GLint
    size: IVec2

const
  vertexSource = """
#version 330 core
uniform mat4 matrix;
uniform mat4 model;
out vec3 normal;

const vec2 corners[6] = vec2[](
  vec2(-1.0, -1.0), vec2(1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, 1.0)
);

void main() {
  int face = gl_VertexID / 6;
  int axis = face / 2;
  float side = face % 2 == 0 ? 1.0 : -1.0;
  vec3 position;
  vec3 facing = vec3(0.0);
  position[axis] = side;
  position[(axis + 1) % 3] = corners[gl_VertexID % 6].x;
  position[(axis + 2) % 3] = corners[gl_VertexID % 6].y;
  facing[axis] = side;
  normal = transpose(inverse(mat3(model))) * facing;
  gl_Position = matrix * vec4(position * 0.5, 1.0);
}
"""
  fragmentSource = """
#version 330 core
in vec3 normal;
out vec4 color;

void main() {
  float light = dot(normalize(normal), normalize(vec3(0.4, 0.8, 0.55)));
  color = vec4(vec3(0.5) * (0.65 + 0.35 * light), 1.0);
}
"""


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
    raise newException(CatchableError, "Cube shader compilation failed: " & $log.cstring)


proc newTexture(): GLuint =
  glGenTextures(1, addr result)
  glBindTexture(GL_TEXTURE_2D, result)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST.GLint)


proc resize(scene: var CubeScene; size: IVec2) =
  if scene.size == size:
    return

  scene.size = size
  glBindTexture(GL_TEXTURE_2D, scene.color)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x, size.y, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glBindTexture(GL_TEXTURE_2D, scene.depth)
  glTexImage2D(
    GL_TEXTURE_2D,
    0,
    GL_DEPTH_COMPONENT32F.GLint,
    size.x,
    size.y,
    0,
    GL_DEPTH_COMPONENT,
    cGL_FLOAT,
    nil
  )


proc newCubeScene*(): CubeScene =
  let vertex = compileShader(GL_VERTEX_SHADER, vertexSource)
  let fragment = compileShader(GL_FRAGMENT_SHADER, fragmentSource)
  result.program = glCreateProgram()
  glAttachShader(result.program, vertex)
  glAttachShader(result.program, fragment)
  glLinkProgram(result.program)
  glDeleteShader(vertex)
  glDeleteShader(fragment)
  result.matrixLocation = glGetUniformLocation(result.program, "matrix")
  result.modelLocation = glGetUniformLocation(result.program, "model")
  result.color = newTexture()
  result.depth = newTexture()
  result.resize(ivec2(1, 1))
  glGenVertexArrays(1, addr result.vertexArray)
  glGenFramebuffers(1, addr result.framebuffer)
  glBindFramebuffer(GL_FRAMEBUFFER, result.framebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, result.color, 0)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, result.depth, 0)
  glBindFramebuffer(GL_FRAMEBUFFER, 0)


proc render*(scene: var CubeScene; size: IVec2; view, projection, model: Mat4) =
  var matrix = projection * view * model
  var placement = model
  scene.resize(ivec2(max(size.x, 1), max(size.y, 1)))
  glBindFramebuffer(GL_FRAMEBUFFER, scene.framebuffer)
  glViewport(0, 0, scene.size.x, scene.size.y)
  glDisable(GL_SCISSOR_TEST)
  glDisable(GL_BLEND)
  glEnable(GL_DEPTH_TEST)
  glDepthFunc(GL_LESS)
  glClearColor(0.11, 0.12, 0.14, 1)
  glClearDepth(1)
  glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
  glUseProgram(scene.program)
  glUniformMatrix4fv(scene.matrixLocation, 1, GL_FALSE, cast[ptr GLfloat](addr matrix))
  glUniformMatrix4fv(scene.modelLocation, 1, GL_FALSE, cast[ptr GLfloat](addr placement))
  glBindVertexArray(scene.vertexArray)
  glDrawArrays(GL_TRIANGLES, 0, 36)
  glBindVertexArray(0)
  glUseProgram(0)
  glDisable(GL_DEPTH_TEST)
  glBindFramebuffer(GL_FRAMEBUFFER, 0)


{.pop.}
