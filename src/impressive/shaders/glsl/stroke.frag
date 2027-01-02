#version 330 core

in vec2 vLocal;
in float vDepth;
in float vRoundness;
flat in vec4 vColor;
flat in vec3 vShape;

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec4 maskColor;

float edgeDistance(vec2 local, float halfWidth, float roundness) {
  if (local.x <= 0.0) {
    return abs(local.y) - halfWidth;
  }

  float radius = roundness * halfWidth;
  vec2 corner = abs(local) - halfWidth + radius;
  return min(max(corner.x, corner.y), 0.0) + length(max(corner, 0.0)) - radius;
}


void main() {
  float coverage = clamp(0.5 - edgeDistance(vLocal, vShape.x, vRoundness), 0.0, 1.0);
  float shown = coverage * vShape.z * visibility(vDepth, vShape.y);
  fragColor = vec4(vColor.rgb, vColor.a * shown);
  maskColor = vec4(1.0, 1.0, 1.0, shown);
}
