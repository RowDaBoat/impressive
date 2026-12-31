#version 330 core

in vec2 vUv;
in vec4 vColor;
in vec2 vLocal;
in vec2 vSize;
in vec4 vRadii;
in float vBorder;
in vec4 vTile;

uniform sampler2D atlas;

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

  if (vBorder > 0.0) {
    vec2 innerHalf = max(halfSize - vBorder, vec2(0.0));
    float innerDistance = roundedBoxDistance(vLocal - halfSize, innerHalf, max(vRadii - vBorder, vec4(0.0)));
    coverage *= clamp(0.5 + innerDistance, 0.0, 1.0);
  }

#ifdef FEATHERED
  coverage *= featherCoverage(drawnPoint());
#endif

  vec2 outside = vLocal - clamp(vLocal, vec2(0.5), max(vSize - 0.5, vec2(0.5)));
  vec2 inside = vBorder < 0.0 ? vUv : vUv - outside * vec2(dFdx(vUv.x), dFdy(vUv.y));
  vec2 halfTexel = 0.5 / vec2(textureSize(atlas, 0));
  vec2 uv = vTile.z > 0.0 ? vTile.xy + clamp(fract(inside) * vTile.zw, halfTexel, vTile.zw - halfTexel) : inside;
  vec4 texel = texture(atlas, uv);
  fragColor = vec4(vColor.rgb * texel.rgb, vColor.a * coverage * texel.a);
  maskColor = vec4(1.0, 1.0, 1.0, coverage * texel.a);
}
