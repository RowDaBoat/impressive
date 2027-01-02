
uniform vec2 viewport;
uniform vec2 origin;
uniform sampler2D depthMap;
uniform bool hasDepth;
uniform bool flipped;
uniform vec2 areaPosition;
uniform vec2 areaSize;

float visibility(float depth, float behind) {
  if (!hasDepth) {
    return 1.0;
  }

  vec2 pixel = vec2(gl_FragCoord.x, viewport.y - gl_FragCoord.y) + origin;
  vec2 fraction = (pixel - areaPosition) / areaSize;
  fraction.y = flipped ? 1.0 - fraction.y : fraction.y;
  ivec2 size = textureSize(depthMap, 0);
  ivec2 texel = clamp(ivec2(fraction * vec2(size)), ivec2(0), size - 1);
  float visible = step(min(depth, 1.0), texelFetch(depthMap, texel, 0).r);
  return mix(behind, 1.0, visible);
}

