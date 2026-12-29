#version 330 core

uniform sampler2D surface;
uniform vec2 source;
uniform vec2 surfaceSize;
uniform int factor;

out vec4 fragColor;


void main() {
  int taps = max(factor / 2, 1);
  float stride = float(factor) / float(taps);
  vec2 corner = source + floor(gl_FragCoord.xy) * float(factor);
  vec2 texel = 1.0 / vec2(textureSize(surface, 0));
  vec4 total = vec4(0.0);

  for (int index = 0; index < taps * taps; index++) {
    vec2 tap = vec2(index % taps, index / taps);
    vec2 point = corner + (tap + 0.5) * stride;
    total += texture(surface, clamp(point, vec2(0.5), surfaceSize - 0.5) * texel);
  }

  fragColor = total / float(taps * taps);
}
