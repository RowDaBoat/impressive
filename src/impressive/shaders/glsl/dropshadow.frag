#version 330 core

uniform sampler2D image;
uniform vec2 imageSize;
uniform vec2 source;
uniform float factor;
uniform vec2 offset;
uniform vec4 color;

out vec4 fragColor;


void main() {
  vec2 point = clamp((gl_FragCoord.xy - offset - source) / factor, vec2(0.5), imageSize - 0.5);
  float coverage = texture(image, point / vec2(textureSize(image, 0))).a * color.a;
  fragColor = vec4(color.rgb * coverage, coverage);
}
