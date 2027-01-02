#version 330 core

in vec2 vUv;
in vec4 vColor;
in vec2 vLocal;
in vec2 vSize;
in vec4 vRadii;
in float vBorder;
in vec4 vTile;

const float gridMode = -1.5;
const float densestLines = 0.5;
const float sparseLines = 0.1;

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec4 maskColor;

float fillCoverage() {
  return clamp(0.5 - vLocal.x, 0.0, 1.0);
}


float lineCoverage(vec2 place, vec2 rate, float halfWidth) {
  vec2 distance = abs(fract(place - 0.5) - 0.5) / max(rate, 1e-9);
  vec2 coverage = clamp(0.5 + halfWidth - distance, 0.0, 1.0);
  coverage *= 1.0 - smoothstep(vec2(sparseLines), vec2(densestLines), rate * halfWidth * 2.0);
  return max(coverage.x, coverage.y);
}


vec4 gridColor(vec2 place, vec2 rate) {
  float every = vRadii.z;
  float minor = vColor.a * lineCoverage(place, rate, vSize.x);
  float major = vTile.a * lineCoverage(place / every, rate / every, vSize.x);
  float fading = 1.0 - smoothstep(0.0, 1.0, length(place - vLocal) / vRadii.w);
  vec3 color = mix(vColor.rgb, vTile.rgb, major / max(major + minor, 1e-6));
  return vec4(color, max(minor, major) * fading);
}


void main() {
  vec2 place = vUv / max(vRadii.y, 1e-12);
  vec2 rate = vec2(length(vec2(dFdx(place.x), dFdy(place.x))), length(vec2(dFdx(place.y), dFdy(place.y))));
  vec4 color = vColor;

  if (vBorder > gridMode) {
    color.a *= fillCoverage();
  } else {
    color = gridColor(place, rate);
  }

  color.a *= visibility(vSize.y, vRadii.x);
  fragColor = color;
  maskColor = vec4(1.0, 1.0, 1.0, color.a);
}
