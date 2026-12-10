#version 330 core

in vec2 vUv;
in vec4 vColor;
in vec2 vLocal;
in vec2 vSize;
in vec4 vRadii;

out vec4 fragColor;

float roundedBoxDistance(vec2 p, vec2 halfSize, vec4 radii) {
  float radius = p.x < 0.0
    ? (p.y < 0.0 ? radii.x : radii.w)
    : (p.y < 0.0 ? radii.y : radii.z);
  vec2 q = abs(p) - halfSize + radius;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}

void main() {
  vec2 halfSize = vSize * 0.5;
  float edgeDistance = roundedBoxDistance(vLocal - halfSize, halfSize, vRadii);
  float coverage = clamp(0.5 - edgeDistance, 0.0, 1.0);
  fragColor = vec4(vColor.rgb, vColor.a * coverage);
}
