{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/sets
import std/tables
import std/importutils
import vmath
import chroma
import ../style
import ../text
import ../layout
import ../image
import ../core {.all.}

privateAccess(Ui)
privateAccess(Handle)


proc naturalSize(style: ComputedStyle; image: Image): Vec2 =
  let pixels = vec2(image.width.float32, image.height.float32)

  if style.width > 0 and style.height > 0:
    return vec2(style.width, style.height)

  if pixels.x <= 0 or pixels.y <= 0:
    return pixels

  if style.width > 0:
    return vec2(style.width, style.width * pixels.y / pixels.x)

  if style.height > 0:
    return vec2(style.height * pixels.x / pixels.y, style.height)

  pixels


proc fitImage(ui: var Ui; node: int; image: Image) =
  let size = ui.nodes[node].style.naturalSize(image)
  ui.nodes[node].style.width = size.x
  ui.nodes[node].style.height = size.y


proc imageAt*(
  ui: var Ui;
  site: Id;
  image: Image;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  result = ui.boxAt(site, "", class, @[backgroundImage(image, slices(0))] & @style)
  ui.fitImage(result.node, image)
  ui.closeBox(result)


template image*(ui: var Ui; source: Image; class: openArray[Class]; style: openArray[Property]): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.imageAt(id, source, withClass(imageClass, class), style)


template image*(ui: var Ui; source: Image): Handle =
  ui.image(source, [], [])


template image*(ui: var Ui; source: Image; class: openArray[Class]): Handle =
  ui.image(source, class, [])


template image*(ui: var Ui; source: Image; style: openArray[Property]): Handle =
  ui.image(source, [], style)


proc iconAt(ui: var Ui; image: Image) =
  let button = ui.stack[^1]
  let icon = ui.imageAt(hash("icon"), image, [widgetIconClass], [])
  let iconTint = ui.nodes[icon.node].style.tint
  ui.nodes[icon.node].style.tint = iconTint.modulate(ui.nodes[button].style.tint)


template iconButton*(ui: var Ui; image: Image; class: openArray[Class]; style: openArray[Property]): Handle =
  ui.box(withClass(iconButtonClass, class), style):
    ui.iconAt(image)


template iconButton*(ui: var Ui; image: Image): Handle =
  ui.iconButton(image, [], [])


template iconButton*(ui: var Ui; image: Image; class: openArray[Class]): Handle =
  ui.iconButton(image, class, [])


template iconButton*(ui: var Ui; image: Image; style: openArray[Property]): Handle =
  ui.iconButton(image, [], style)


{.pop.}
