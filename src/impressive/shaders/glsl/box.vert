#version 330 core

layout(location = 0) in vec2 position;
layout(location = 1) in vec2 uv;
layout(location = 2) in vec4 color;
layout(location = 3) in vec2 local;
layout(location = 4) in vec2 size;
layout(location = 5) in vec4 radii;
layout(location = 6) in float border;
layout(location = 7) in vec4 tile;

uniform vec2 viewport;
uniform vec2 origin;

out vec2 vUv;
out vec4 vColor;
out vec2 vLocal;
out vec2 vSize;
out vec4 vRadii;
out float vBorder;
out vec4 vTile;

void main() {
  vec2 deviceCoordinates = (position - origin) / viewport * 2.0 - 1.0;
  gl_Position = vec4(deviceCoordinates.x, -deviceCoordinates.y, 0.0, 1.0);
  vUv = uv;
  vColor = color;
  vLocal = local;
  vSize = size;
  vRadii = radii;
  vBorder = border;
  vTile = tile;
}
