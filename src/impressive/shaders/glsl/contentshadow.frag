#version 330 core

uniform sampler2D image;
uniform sampler2D mask;
uniform vec2 imageSize;
uniform vec2 source;
uniform float factor;
uniform vec2 offset;
uniform vec4 color;
uniform bool inner;

out vec4 fragColor;


void main() {
  vec2 point = clamp((gl_FragCoord.xy - offset - source) / factor, vec2(0.5), imageSize - 0.5);
  float covered = texture(image, point / vec2(textureSize(image, 0))).a;
  float shape = texture(mask, gl_FragCoord.xy / vec2(textureSize(mask, 0))).a;
  float coverage = (inner ? (1.0 - covered) * shape : covered * (1.0 - shape)) * color.a;
  fragColor = vec4(color.rgb * coverage, coverage);
}
