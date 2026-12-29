# IIP-17 - Clipping masks
**Status:** Open


## Requirement
Boxes clip their content to rectangles only, by scissor. Clipping to any other shape (rounded corners, an image's alpha, a path) needs a mask, and masks need to nest.


## Decisions
- Deferred until something needs a mask, no current use does.
- No clipping to rounded corners for now. A box flush with a rounded parent sets its own radius, as window titles do, using their `checked` state while collapsed.
- Masks through a stencil buffer, in Impressive's renderer and in `vexel`.


## Solution
- An 8 bit stencil attachment on `GlRenderer`'s cache and layer targets. The host's window needs none, the UI is drawn offscreen.
- Commands to begin and end a mask in `DrawList`:
  - Begin draws the shape where the stencil equals the current depth, incrementing it, without writing color.
  - Content draws where the stencil equals the new depth.
  - End draws the shape again, decrementing it.
- Each layer target counts its own depth from 0. A layer is composited with the depth of the surface below it.
- The mask's shader discards fragments outside the shape, the stencil is written regardless of color.
- Tile hashes include the masks over a quad, so changing a mask redraws its content. Redrawing an area clears its stencil first.


## Changes in vexel
`vexel` only supports depth: `Depth32F`, always tested with `Less` and always written, with the stencil state hardcoded to do nothing. Suggested changes, with defaults that keep today's behavior:
- A `Depth32FStencil8` texture format. On the web it maps to `Depth24PlusStencil8`, `Depth32FloatStencil8` is an optional feature there.
- Attachment views covering both the depth and stencil aspects. Current depth views are `DepthOnly`, which sampling still needs.
- Stencil load, store and clear in `rasterPass` and `clearPass`.
- Stencil state in `Rasterizer`: comparison, operations, read and write masks.
- Depth state in `Rasterizer`: comparison, and whether it writes. UI drawn at a single depth fails `Less`.
- A switch in `Rasterizer` to not write color.
- A `stencilReference` raster command.

```nim
let pushMask = rasterizer(vertex, maskFragment, @[target, depth], bindings,
  depth = depthIgnored,
  colorWrites = false,
  stencil = stencil(Equal, pass = Increment))

pushMask.raster(stencilReference(0), draw(mesh))
content.raster(stencilReference(1), draw(mesh))
```

Start with a small stencil sample: WGVK has the code for combined depth and stencil formats, but it was only read, not run. It ignores the stencil state for `Stencil8` alone.


## Constraints
- A stencil has no partial coverage, so mask edges are jagged without multisampling, which `vexel` doesn't have.
- A `vexel` pass has one rasterizer, so every mask change is a new render pass until rasterizers can be switched within one.


## Alternatives
Both have smooth edges and need no stencil:
- Rounded boxes clipped in the fragment shaders, without offscreen textures. Nested clips need a list of rounded boxes per draw.
- Layers multiplied by a mask's alpha when composited, for any shape, soft ones included, at the cost of an offscreen texture per mask.


## Notes
Compositing layers in `vexel` needs configurable blending, with or without masks: its fixed blend state overwrites the target's alpha.
