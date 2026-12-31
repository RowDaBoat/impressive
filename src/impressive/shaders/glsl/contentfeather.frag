#version 330 core

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec4 maskColor;


void main() {
  float fade = featherCoverage(drawnPoint());
  fragColor = vec4(fade);
  maskColor = vec4(fade);
}
