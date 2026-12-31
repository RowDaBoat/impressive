#version 330 core

in vec4 vColor;
in vec2 vLocal;
in vec2 vSize;
in vec4 vRadii;
in float vBorder;
in vec4 vTile;

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec4 maskColor;

const float eighth = 0.785398163;


struct Place {
  float along;
  float across;
  bool horizontal;
  vec2 past;
};


float cornerOf(vec2 p, vec4 radii) {
  return p.x < 0.0
    ? (p.y < 0.0 ? radii.x : radii.w)
    : (p.y < 0.0 ? radii.y : radii.z);
}


float roundedSquareDistance(vec2 point, float halfSize, float radius) {
  vec2 q = abs(point) - halfSize + radius;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}


float roundedBoxDistance(vec2 p, vec2 halfSize, vec4 radii) {
  float radius = cornerOf(p, radii);
  vec2 q = abs(p) - halfSize + radius;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}


Place placeAlong(vec2 p, vec2 path, float radius) {
  vec2 fromCenter = abs(p) - path + radius;
  vec2 past = abs(p) - path;

  if (radius > 0.0 && min(fromCenter.x, fromCenter.y) > 0.0) {
    float turned = atan(fromCenter.y, fromCenter.x) - eighth;
    return Place(abs(turned) * radius, length(fromCenter) - radius, turned > 0.0, vec2(-1.0));
  }

  bool horizontal = past.y > past.x;
  float straight = max(horizontal ? -fromCenter.x : -fromCenter.y, 0.0);
  return Place(radius * eighth + straight, horizontal ? past.y : past.x, horizontal, past);
}


float sideLength(vec2 p, vec2 path, vec4 radii, bool horizontal) {
  vec2 corners = horizontal
    ? (p.y < 0.0 ? radii.xy : radii.wz)
    : (p.x < 0.0 ? radii.xw : radii.yz);
  float straight = (horizontal ? path.x : path.y) * 2.0;
  return straight + (corners.x + corners.y) * (eighth - 1.0);
}


float dashDistance(Place place, float side, float halfWidth) {
  float dashLength = vTile.x;
  float roundness = vTile.z;
  float period = side / max(floor(side / (dashLength + vTile.y)), 1.0);
  float beyond = abs(place.along - period * floor(place.along / period + 0.5)) - dashLength * 0.5;

  if (min(place.past.x, place.past.y) > 0.0) {
    float joint = roundness * max(1.0 - dashLength / (halfWidth * 2.0), 0.0);
    return roundedSquareDistance(place.past, halfWidth, joint * halfWidth);
  }

  float corner = beyond > 0.0 ? roundness * halfWidth : 0.0;
  return roundedSquareDistance(vec2(max(beyond, 0.0), place.across), halfWidth, corner);
}


void main() {
  vec2 halfSize = vSize * 0.5;
  vec2 p = vLocal - halfSize;
  float halfWidth = vBorder * 0.5;
  float outer = roundedBoxDistance(p, halfSize, vRadii);
  float inner = roundedBoxDistance(p, max(halfSize - vBorder, vec2(0.0)), max(vRadii - vBorder, vec4(0.0)));
  vec4 pathRadii = max(vRadii - halfWidth, vec4(0.0));
  vec2 path = max(halfSize - halfWidth, vec2(0.0));
  Place place = placeAlong(p, path, cornerOf(p, pathRadii));
  float side = sideLength(p, path, pathRadii, place.horizontal);
  float edgeDistance = max(max(outer, -inner), dashDistance(place, side, halfWidth));
  float coverage = clamp(0.5 - edgeDistance, 0.0, 1.0);

#ifdef FEATHERED
  coverage *= featherCoverage(drawnPoint());
#endif

  fragColor = vec4(vColor.rgb, vColor.a * coverage);
  maskColor = vec4(1.0, 1.0, 1.0, coverage);
}
