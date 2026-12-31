#version 330 core

in vec2 vUv;
in vec4 vColor;
in vec2 vLocal;
in vec2 vSize;
in vec4 vRadii;
in vec4 vTile;

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec4 maskColor;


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

#ifdef FEATHERED
  coverage *= featherCoverage(drawnPoint());
#endif

  float crease = min(vUv.x, vUv.y) * (1.0 - max(vUv.x, vUv.y));
  vec4 color = vColor - vTile * crease;
  fragColor = vec4(color.rgb, color.a * coverage);
  maskColor = vec4(1.0, 1.0, 1.0, coverage);
}
