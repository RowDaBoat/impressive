{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import opengl
import vmath

type
  Waves* = object
    program: GLuint
    vertexArray: GLuint
    resolutionLocation: GLint
    timeLocation: GLint
    cameraLocation: GLint
    camera: Vec2

const
  follow = 2.5'f32
  vertexSource = """
#version 330 core
void main() {
  vec2 corner = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
  gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
}
"""
  fragmentSource = """
#version 330 core
uniform vec2 resolution;
uniform float time;
uniform vec2 camera;
out vec4 color;

float wave(float shift, float height, float amplitude, float frequency, float phase) {
  return height + amplitude * sin(shift * frequency + phase);
}

float comeAndGo(float amplitude, float frequency) {
  return amplitude * sin(time * frequency);
}

float falloff(float height, float limit, float base, float multiplier) {
  return max(0.0, base - multiplier * sqrt(abs(height - limit)));
}

void main() {
  vec2 point = (2.0 * gl_FragCoord.xy - resolution) / resolution.y - camera * vec2(0.1, 0.06);
  float waves[3] = float[](
    wave(comeAndGo(7.5, 0.125), -0.25, 0.125, 1.0, point.x),
    wave(comeAndGo(7.5, 0.2), -0.15, 0.25, 1.25, point.x),
    wave(comeAndGo(7.5, 0.125), -0.5, 0.125, 1.125, point.x)
  );
  float light = 0.0;

  for (int index = 0; index < 3; index++) {
    float above = falloff(point.y, waves[index], 0.5, 1.125);
    float below = falloff(point.y, waves[index], 0.5, 5.0);
    light += point.y > waves[index] ? above : below;
  }

  color = vec4(vec3(1.0, 0.7, 0.0) * light * 0.5, 1.0);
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
    raise newException(CatchableError, "Waves shader compilation failed: " & $log.cstring)


proc linkProgram(vertex, fragment: GLuint): GLuint =
  result = glCreateProgram()
  glAttachShader(result, vertex)
  glAttachShader(result, fragment)
  glLinkProgram(result)
  glDeleteShader(vertex)
  glDeleteShader(fragment)
  var status: GLint
  glGetProgramiv(result, GL_LINK_STATUS, addr status)

  if status == 0:
    var log = newString(1024)
    glGetProgramInfoLog(result, log.len.GLsizei, nil, log.cstring)
    raise newException(CatchableError, "Waves program link failed: " & $log.cstring)


proc newWaves*(): Waves =
  let vertex = compileShader(GL_VERTEX_SHADER, vertexSource)
  let fragment = compileShader(GL_FRAGMENT_SHADER, fragmentSource)
  result.program = linkProgram(vertex, fragment)
  result.resolutionLocation = glGetUniformLocation(result.program, "resolution")
  result.timeLocation = glGetUniformLocation(result.program, "time")
  result.cameraLocation = glGetUniformLocation(result.program, "camera")
  glGenVertexArrays(1, addr result.vertexArray)


proc draw*(waves: var Waves; framebufferSize: IVec2; time, delta: float32; target: Vec2) =
  waves.camera += (target - waves.camera) * min(delta * follow, 1)
  glViewport(0, 0, framebufferSize.x.GLsizei, framebufferSize.y.GLsizei)
  glDisable(GL_BLEND)
  glUseProgram(waves.program)
  glUniform2f(waves.resolutionLocation, framebufferSize.x.float32, framebufferSize.y.float32)
  glUniform1f(waves.timeLocation, time)
  glUniform2f(waves.cameraLocation, waves.camera.x, waves.camera.y)
  glBindVertexArray(waves.vertexArray)
  glDrawArrays(GL_TRIANGLES, 0, 3)
  glBindVertexArray(0)
  glUseProgram(0)


{.pop.}
