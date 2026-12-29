#version 330 core

in vec2 vLocal;

uniform sampler2D image;
uniform vec2 imageSize;
uniform vec2 source;
uniform float factor;
uniform vec2 size;
uniform vec4 radii;
uniform float opacity;
uniform bool erase;

out vec4 fragColor;


float roundedBoxDistance(vec2 p, vec2 halfSize, vec4 radii) {
  float radius = p.x < 0.0
    ? (p.y < 0.0 ? radii.x : radii.w)
    : (p.y < 0.0 ? radii.y : radii.z);
  vec2 q = abs(p) - halfSize + radius;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}


void main() {
  vec2 halfSize = size * 0.5;
  float edgeDistance = roundedBoxDistance(vLocal - halfSize, halfSize, radii);
  float slope = max(length(vec2(dFdx(edgeDistance), dFdy(edgeDistance))), 1e-4);
  float coverage = clamp(0.5 - edgeDistance / slope, 0.0, 1.0) * opacity;
  vec2 point = clamp((gl_FragCoord.xy - source) / factor, vec2(0.5), imageSize - 0.5);
  vec4 blurred = texture(image, point / vec2(textureSize(image, 0)));
  fragColor = erase ? vec4(coverage) : blurred * coverage;
}
