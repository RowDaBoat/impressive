#version 330 core

layout(location = 0) in vec4 opening;
layout(location = 1) in vec4 closing;
layout(location = 2) in vec4 ends;
layout(location = 3) in vec3 shape;
layout(location = 4) in vec4 color;
layout(location = 5) in vec2 depths;

uniform vec2 viewport;
uniform vec2 origin;

const int steps = 8;
const float fringe = 1.0;

out vec2 vLocal;
out float vDepth;
out float vRoundness;
flat out vec4 vColor;
flat out vec3 vShape;

vec2 pointAt(float t) {
  float rest = 1.0 - t;
  return opening.xy * (rest * rest * rest) + opening.zw * (3.0 * rest * rest * t) +
    closing.xy * (3.0 * rest * t * t) + closing.zw * (t * t * t);
}


vec2 directionAt(float t) {
  float rest = 1.0 - t;
  vec2 velocity = (opening.zw - opening.xy) * (rest * rest) +
    (closing.xy - opening.zw) * (2.0 * rest * t) + (closing.zw - closing.xy) * (t * t);
  return normalize(dot(velocity, velocity) > 1e-12 ? velocity : closing.zw - opening.xy);
}


void main() {
  int row = gl_VertexID / 2;
  float side = float(gl_VertexID % 2) * 2.0 - 1.0;
  float t = clamp(float(row - 1) / float(steps), 0.0, 1.0);
  float reach = shape.x + fringe;
  float cap = row < 2 ? ends.z : ends.w;
  float overrun = (row == 0 || row == steps + 2) && cap >= 0.0 ? reach : 0.0;
  vec2 direction = directionAt(t);
  float across = reach * side;
  vec2 normal = vec2(-direction.y, direction.x);
  vec2 offset = (normal + direction * mix(ends.x, ends.y, t)) * across;
  vec2 position = pointAt(t) + offset + direction * (row == 0 ? -overrun : overrun);
  vec2 deviceCoordinates = (position - origin) / viewport * 2.0 - 1.0;
  gl_Position = vec4(deviceCoordinates.x, -deviceCoordinates.y, 0.0, 1.0);
  vLocal = vec2(overrun, across);
  vRoundness = cap;
  vDepth = mix(depths.x, depths.y, t);
  vColor = color;
  vShape = shape;
}
