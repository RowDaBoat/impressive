uniform vec2 viewport;
uniform vec2 origin;
uniform vec2 featherPosition;
uniform vec2 featherSize;
uniform vec4 featherRadii;
uniform vec4 featherWidths;


vec2 drawnPoint() {
  return origin + vec2(gl_FragCoord.x, viewport.y - gl_FragCoord.y);
}


float cornerFade(vec2 depth, float radius, vec2 widths) {
  vec2 reach = max(vec2(radius), widths);
  vec2 inward = max(1.0 - depth / max(reach, vec2(1e-3)), 0.0) * vec2(greaterThan(widths, vec2(0.0)));
  float outward = length(inward);

  if (outward <= 0.0) {
    return 1.0;
  }

  vec2 facing = inward * inward / (outward * outward);
  float rate = dot(reach / max(widths, vec2(1e-3)), facing);
  return clamp((1.0 - outward) * rate, 0.0, 1.0);
}


float featherCoverage(vec2 point) {
  vec2 low = point - featherPosition;
  vec2 high = featherSize - low;
  float topLeft = cornerFade(low, featherRadii.x, featherWidths.wx);
  float topRight = cornerFade(vec2(high.x, low.y), featherRadii.y, featherWidths.yx);
  float bottomRight = cornerFade(high, featherRadii.z, featherWidths.yz);
  float bottomLeft = cornerFade(vec2(low.x, high.y), featherRadii.w, featherWidths.wz);
  float fade = min(min(topLeft, topRight), min(bottomRight, bottomLeft));
  return fade * fade * (3.0 - 2.0 * fade);
}


