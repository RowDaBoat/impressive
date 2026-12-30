#version 330 core

uniform sampler2D layer;
uniform sampler2D coverage;
uniform ivec2 offset;
uniform float opacity;

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec4 maskColor;

void main() {
  fragColor = texelFetch(layer, ivec2(gl_FragCoord.xy) - offset, 0) * opacity;
  maskColor = texelFetch(coverage, ivec2(gl_FragCoord.xy) - offset, 0) * opacity;
}
