#version 330 core

uniform sampler2D image;
uniform vec2 size;
uniform vec2 direction;
uniform float deviation;

out vec4 fragColor;


vec4 imageColor(vec2 point) {
  return texture(image, clamp(point, vec2(0.5), size - 0.5) / vec2(textureSize(image, 0)));
}


float weight(float offset) {
  return exp(-0.5 * offset * offset / (deviation * deviation));
}


void main() {
  int reach = int(ceil(deviation * 3.0));
  vec4 total = imageColor(gl_FragCoord.xy);
  float weights = 1.0;

  for (int index = 1; index <= reach; index += 2) {
    float near = weight(float(index));
    float far = weight(float(index + 1));
    float pair = near + far;
    vec2 offset = direction * (float(index) + far / max(pair, 1e-20));
    total += (imageColor(gl_FragCoord.xy + offset) + imageColor(gl_FragCoord.xy - offset)) * pair;
    weights += pair * 2.0;
  }

  fragColor = total / weights;
}
