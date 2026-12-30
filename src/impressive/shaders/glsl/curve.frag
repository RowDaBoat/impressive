#version 330 core

in vec4 vColor;
in vec2 vLocal;
in vec4 vRadii;
in float vBorder;
in vec4 vTile;

uniform samplerBuffer pieces;

const float nearlyStraight = 0.15;
const int refiningSteps = 3;

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec4 maskColor;

float dot2(vec2 v) {
  return dot(v, v);
}


float segmentDistance(vec2 point, vec2 start, vec2 finish) {
  vec2 direction = finish - start;
  float t = clamp(dot(point - start, direction) / max(dot2(direction), 1e-12), 0.0, 1.0);
  return length(point - (start + direction * t));
}


float refinedDistance(vec2 point, vec2 start, vec2 finish, vec2 a, vec2 b) {
  vec2 chord = finish - start;
  float t = clamp(dot(point - start, chord) / max(dot2(chord), 1e-12), 0.0, 1.0);

  for (int index = 0; index < refiningSteps; index++) {
    vec2 offset = start - point + (2.0 * a + b * t) * t;
    vec2 velocity = 2.0 * (a + b * t);
    t = clamp(t - dot(offset, velocity) / max(dot2(velocity), 1e-12), 0.0, 1.0);
  }

  return length(start - point + (2.0 * a + b * t) * t);
}


float quadraticDistance(vec2 point, vec2 start, vec2 control, vec2 finish) {
  vec2 a = control - start;
  vec2 b = start - 2.0 * control + finish;
  float refined = refinedDistance(point, start, finish, a, b);

  if (dot2(b) < nearlyStraight * nearlyStraight * dot2(a)) {
    return refined;
  }

  vec2 c = a * 2.0;
  vec2 d = start - point;
  float kk = 1.0 / dot2(b);
  float kx = kk * dot(a, b);
  float ky = kk * (2.0 * dot2(a) + dot(d, b)) / 3.0;
  float kz = kk * dot(d, a);
  float p = ky - kx * kx;
  float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
  float h = q * q + 4.0 * p * p * p;

  if (h >= 0.0) {
    h = sqrt(h);
    vec2 x = (vec2(h, -h) - q) * 0.5;
    vec2 roots = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
    float t = clamp(roots.x + roots.y - kx, 0.0, 1.0);
    return min(refined, length(d + (c + b * t) * t));
  }

  float z = sqrt(-p);
  float v = acos(clamp(q / (p * z * 2.0), -1.0, 1.0)) / 3.0;
  float m = cos(v);
  float n = sin(v) * 1.732050808;
  vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
  float nearest = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
  return min(refined, sqrt(nearest));
}


float pieceDistance(vec2 point, int index) {
  vec4 first = texelFetch(pieces, index * 2);
  vec4 second = texelFetch(pieces, index * 2 + 1);

  if (second.z > 0.5) {
    return segmentDistance(point, first.xy, second.xy);
  }

  return quadraticDistance(point, first.xy, first.zw, second.xy);
}


float roundedSquareDistance(vec2 point, float halfSize, float radius) {
  vec2 q = abs(point) - halfSize + radius;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}


float capDistance(vec2 point, vec2 end, vec2 outward, float halfWidth, float roundness) {
  vec2 normal = vec2(-outward.y, outward.x);
  vec2 local = vec2(dot(point - end, outward), dot(point - end, normal));
  return roundedSquareDistance(local, halfWidth, roundness * halfWidth);
}


float edgeDistance(vec2 point, int first, int count, float centerDistance, float halfWidth) {
  float roundness = vBorder;

  if (roundness < 0.0) {
    return centerDistance - halfWidth;
  }

  vec2 start = texelFetch(pieces, first * 2).xy;
  vec2 finish = texelFetch(pieces, (first + count - 1) * 2 + 1).xy;
  vec2 startOutward = -vTile.xy;
  vec2 finishOutward = vTile.zw;

  if (dot(point - start, startOutward) > 0.0) {
    return capDistance(point, start, startOutward, halfWidth, roundness);
  }

  if (dot(point - finish, finishOutward) > 0.0) {
    return capDistance(point, finish, finishOutward, halfWidth, roundness);
  }

  return centerDistance - halfWidth;
}


void main() {
  int first = int(vRadii.x + 0.5);
  int count = int(vRadii.y + 0.5);
  float halfWidth = vRadii.z;
  float fade = vRadii.w;
  float distance = 1e20;

  for (int index = first; index < first + count; index++) {
    distance = min(distance, pieceDistance(vLocal, index));
  }

  float coverage = clamp(0.5 - edgeDistance(vLocal, first, count, distance, halfWidth), 0.0, 1.0);
  fragColor = vec4(vColor.rgb, vColor.a * coverage * fade);
  maskColor = vec4(1.0, 1.0, 1.0, coverage * fade);
}
