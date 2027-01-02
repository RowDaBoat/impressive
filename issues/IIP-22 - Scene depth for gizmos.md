# IIP-22 - Scene depth for gizmos
**Status:** Open


## Problem
Gizmos dim or hide what lies behind objects, so they need the scene's depth. `vexel`'s raytracers and Hyperscreens don't output it:

| Renderer | Today |
|---|---|
| `vexel`'s `raytrace-raygen.glsl` | No depth |
| `vexeled`'s copy of `raytrace-raygen.glsl` | Distance along the ray / 200, in `Rgba8`: steps of 0.78 units, nothing past 200 |
| `shading-raygen.glsl`, for `RadianceShading` and `DiffuseShading` | No depth |
| Hyperscreen 1 and 2 | No depth; `march` finds the distance, and only the face is kept |

Hyperscreens and shadings overwrite the whole color target, so a depth written only by the raytracer may not match the picture.

Most of the change belongs in `vexel`. `vexeled` owns the targets, its own shader copies, and the Depth render mode.


## Depth texture
The same values a rasterizer leaves in its depth buffer, for any renderer:
- `clip = camera.matrix * vec4(hitPoint, 1.0)`, `depth = clip.z / clip.w`, clamped to 0..1.
- 0 is the near plane, 1 is the far plane or no hit. It matches `Camera.projection`, and the depth that rasterizers clear to 1 and compare with `Less`.
- One 32-bit float channel. 16 bits are too few: with near 0.1, steps near 1 are about 0.0005, and everything past 200 units falls in the last one.
- Same size and row order as the color target. Raytraced targets have their first row at the bottom, so gizmos read them flipped.


## vexel: texture format
`Depth32F` can't be bound as a storage image, so raygen and compute shaders can't write it. Add `R32F` to `TextureFormat`:
- `wgpuFormatOf`: `R32Float`.
- `storageQualifierOf`: `r32f`. `storageFormatOf`: `r32float`.
- `bytesPerTexelOf`: 4, with its encode and decode.
- It isn't filterable, like `Rgba32F`: shaders read it with `texelFetch`.


## vexel: shared depth function
`scene-depth.glsl`, included by every shader that writes depth:
```glsl
const float emptyDepth = 1.0;

float sceneDepthOf(vec3 point) {
    vec4 clip = camera.matrix * vec4(point, 1.0);
    return clamp(clip.z / clip.w, 0.0, 1.0);
}
```
The output is bound as `sceneDepth`, since `DiffuseShading` already binds its probes as `depth`.


## vexel: raytracing pipelines
- `raytrace-raygen.glsl`: bind `sceneDepth`, and write `sceneDepthOf(origin + direction * distance)`.
- `voxel-shade.glsl` already returns `gl_HitTEXT` in `payload.a`.
- `raytrace-miss.glsl` returns `gl_RayTmaxEXT`, which looks like a hit at 1000 units. It should return -1, and raygen writes `emptyDepth` for negative distances.
- `shading-raygen.glsl`: the same, for both shadings. It ignores `payload.a`, so `shading-shade.glsl` and `diffuse-shading-shade.glsl` can return `gl_HitTEXT` there, and `shading-miss.glsl` and `diffuse-shading-miss.glsl` return -1.
- `radianceShading(target, depth)` and `diffuseShading(target, depth)` take the depth texture and bind it in their `shadingRaytracerFor`.
- The raytrace samples bind a depth texture too.

Probe and gather raygens don't draw the picture, and stay as they are.


## vexel: Hyperscreen 1 and 2
Both use `hyperscreen-visibility-compute.glsl`, so most of the change is shared:
- `PixelFace` gains `depth: float32`, in both pipelines. It costs 4 bytes per pixel of `pixelFaces`.
- `hyperscreen-visibility-compute.glsl` keeps the world ray, and stores `sceneDepthOf(ray.origin + ray.direction * hit.distance)`, or `emptyDepth` on a miss. `volumeRayOf` doesn't normalize the direction, so `hit.distance` is already a world distance.
- `hyperscreen-resolve-compute.glsl` and `hyperscreen2-resolve-compute.glsl` write the pixel's depth to `sceneDepth`, beside the color, with `emptyDepth` where there is no face.
- `renderHyperscreensOn(target, depth)` and `renderHyperscreens2On(target, depth)` take the depth texture. `HyperscreenSources` and `addStylizer` carry it to the resolve bindings.
- With a `resolutionDivisor` above 1, depth is as coarse as the color.

Denoising, reservoirs and the light passes work on faces and don't change.


## vexeled
- `depthTarget` becomes `R32F`, and is passed to the raytracer, both shadings and both Hyperscreens. The last pass to write the color also writes the depth, so they always match.
- Copy the changed shaders to `vexeled/shaders`, or settle VIP-32 first, and there is a single copy.
- The Depth render mode needs its own fragment shader: clip depth is almost white past a few units. It turns depth back into a distance with the camera's near and far, and divides by a range.
- Hand `depthTarget` to the gizmos once Impressive has a renderer there.


## Checks
- A scene drawn by the raytracer, each shading, and Hyperscreen 1 and 2 gives the same depth, within the Hyperscreens' resolution.
- `sceneDepthOf` of a point matches `camera.projection * view * point` computed on the CPU, for perspective and orthographic cameras.
- Pixels with no hit are exactly 1.


## Later
- A `Depth32F` copy, for rasterizers that test against a raytraced scene: a full screen pass that writes `gl_FragDepth`.
