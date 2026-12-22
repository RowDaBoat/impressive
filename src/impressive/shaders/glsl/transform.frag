#version 330 core

in vec2 vLocal;

uniform sampler2D layer;
uniform vec2 size;
uniform float opacity;

const int maximumTaps = 8;
const float tapSlop = 0.05;

out vec4 fragColor;

vec4 layerColor(vec2 local) {
  vec2 inside = clamp(local, vec2(0.5), size - 0.5);
  return texture(layer, vec2(inside.x, size.y - inside.y) / vec2(textureSize(layer, 0)));
}


void main() {
  vec2 across = dFdx(vLocal);
  vec2 down = dFdy(vLocal);
  ivec2 taps = clamp(ivec2(ceil(vec2(length(across), length(down)) - tapSlop)), ivec2(1), ivec2(maximumTaps));
  vec4 total = vec4(0.0);

  for (int index = 0; index < taps.x * taps.y; index++) {
    vec2 tap = vec2(index % taps.x, index / taps.x);
    vec2 offset = (tap + 0.5) / vec2(taps) - 0.5;
    total += layerColor(vLocal + across * offset.x + down * offset.y);
  }

  fragColor = total / float(taps.x * taps.y) * opacity;
}
