#version 330 core

uniform sampler2D layer;
uniform ivec2 offset;
uniform float opacity;

out vec4 fragColor;

void main() {
  fragColor = texelFetch(layer, ivec2(gl_FragCoord.xy) - offset, 0) * opacity;
}
