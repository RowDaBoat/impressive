#version 330 core

uniform mat3 matrix;
uniform vec2 region;
uniform vec2 size;
uniform vec2 origin;
uniform vec2 viewport;

const float margin = 8.0;

out vec2 vLocal;

void main() {
  vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1);
  vLocal = mix(vec2(-margin), size + margin, corner);
  vec3 projected = matrix * vec3(region + vLocal, 1.0);
  vec2 position = (projected.xy - origin * projected.z) / viewport * 2.0 - projected.z;
  gl_Position = vec4(position.x, -position.y, 0.0, projected.z);
}
