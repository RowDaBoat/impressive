#version 330 core

in vec4 vColor;
in vec2 vLocal;
in vec2 vSize;
in vec4 vRadii;
in float vBorder;
in vec4 vTile;

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec4 maskColor;

const int slabs = 12;


float roundedBoxDistance(vec2 p, vec2 halfSize, vec4 radii) {
  float radius = p.x < 0.0
    ? (p.y < 0.0 ? radii.x : radii.w)
    : (p.y < 0.0 ? radii.y : radii.z);
  vec2 q = abs(p) - halfSize + radius;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}


vec2 gaussianIntegral(vec2 x, float deviation) {
  vec2 scaled = x / (deviation * sqrt(2.0));
  vec2 a = abs(scaled);
  vec2 series = 1.0 + (0.278393 + (0.230389 + (0.000972 + 0.078108 * a) * a) * a) * a;
  series *= series;
  return 0.5 + 0.5 * sign(scaled) * (1.0 - 1.0 / (series * series));
}


vec2 cornerInsets(float y, float halfHeight, vec4 radii) {
  vec2 corners = y < 0.0 ? radii.xy : radii.wz;
  vec2 depth = max(abs(y) - halfHeight + corners, vec2(0.0));
  return corners - sqrt(max(corners * corners - depth * depth, vec2(0.0)));
}


float rowCoverage(vec2 p, float y, vec2 halfSize, vec4 radii, float deviation) {
  vec2 insets = min(cornerInsets(y, halfSize.y, radii), halfSize.xx);
  vec2 ends = vec2(insets.x - halfSize.x, halfSize.x - insets.y);
  vec2 integrals = gaussianIntegral(ends - p.x, deviation);
  return max(integrals.y - integrals.x, 0.0);
}


float blurredCoverage(vec2 p, vec2 halfSize, vec4 radii, float deviation) {
  float reach = deviation * 3.0;
  float low = clamp(p.y - reach, -halfSize.y, halfSize.y);
  float high = clamp(p.y + reach, -halfSize.y, halfSize.y);
  float thickness = (high - low) / float(slabs);
  float coverage = 0.0;

  for (int index = 0; index < slabs; index++) {
    float start = low + thickness * float(index);
    vec2 weights = gaussianIntegral(vec2(start, start + thickness) - p.y, deviation);
    float row = rowCoverage(p, start + thickness * 0.5, halfSize, radii, deviation);
    coverage += (weights.y - weights.x) * row;
  }

  return coverage;
}


void main() {
  vec2 halfSize = vSize * 0.5;
  vec2 p = vLocal - halfSize;
  bool inner = vTile.z > 0.0;
  float boxDistance = roundedBoxDistance(p + vTile.xy, halfSize, vRadii);
  float shadowDistance = roundedBoxDistance(p, halfSize, vRadii);
  float shape = clamp(0.5 - boxDistance, 0.0, 1.0);

#ifdef FEATHERED
  shape *= featherCoverage(drawnPoint());
#endif

  float visible = inner ? shape : 1.0 - shape;
  bool unshaded = inner && shadowDistance < -1.5 * max(vBorder, 1.0);

  if (visible <= 0.0 || unshaded) {
    discard;
  }

  float coverage = vBorder > 0.0
    ? blurredCoverage(p, halfSize, vRadii, max(vBorder * 0.5, 0.5))
    : clamp(0.5 - shadowDistance, 0.0, 1.0);
  float shade = inner ? 1.0 - coverage : coverage;
  fragColor = vec4(vColor.rgb, vColor.a * shade * visible);
  maskColor = vec4(0.0);
}
