import std/strutils

const
  featherGlsl = staticRead("shaders/glsl/feather.glsl")
  visibilityGlsl = staticRead("shaders/glsl/visibility.glsl")


proc withFeather(source: string): string =
  let body = source.find('\n') + 1
  source[0 ..< body] & "#define FEATHERED\n" & featherGlsl & source[body .. ^1]


proc withVisibility(source: string): string =
  let body = source.find('\n') + 1
  source[0 ..< body] & visibilityGlsl & source[body .. ^1]


const
  boxVertexGlsl* = staticRead("shaders/glsl/box.vert")
  boxFragmentGlsl* = staticRead("shaders/glsl/box.frag")
  curveFragmentGlsl* = staticRead("shaders/glsl/curve.frag")
  strokeVertexGlsl* = staticRead("shaders/glsl/stroke.vert")
  strokeFragmentGlsl* = staticRead("shaders/glsl/stroke.frag").withVisibility
  gizmoFragmentGlsl* = staticRead("shaders/glsl/gizmo.frag").withVisibility
  shadowFragmentGlsl* = staticRead("shaders/glsl/shadow.frag")
  layerVertexGlsl* = staticRead("shaders/glsl/layer.vert")
  layerFragmentGlsl* = staticRead("shaders/glsl/layer.frag")
  transformVertexGlsl* = staticRead("shaders/glsl/transform.vert")
  transformFragmentGlsl* = staticRead("shaders/glsl/transform.frag")
  downsampleFragmentGlsl* = staticRead("shaders/glsl/downsample.frag")
  blurFragmentGlsl* = staticRead("shaders/glsl/blur.frag")
  backdropFragmentGlsl* = staticRead("shaders/glsl/backdrop.frag").withFeather
  contentFeatherFragmentGlsl* = staticRead("shaders/glsl/contentfeather.frag").withFeather
  contentShadowFragmentGlsl* = staticRead("shaders/glsl/contentshadow.frag")
  gradientFragmentGlsl* = staticRead("shaders/glsl/gradient.frag")
  dashedBorderFragmentGlsl* = staticRead("shaders/glsl/dashedborder.frag")
  featheredBoxFragmentGlsl* = boxFragmentGlsl.withFeather
  featheredShadowFragmentGlsl* = shadowFragmentGlsl.withFeather
  featheredGradientFragmentGlsl* = gradientFragmentGlsl.withFeather
  featheredDashedBorderFragmentGlsl* = dashedBorderFragmentGlsl.withFeather
