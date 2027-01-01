{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/options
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
  let extent = vec2(image.width.float32, image.height.float32)

  if extent.x <= 0 or extent.y <= 0:
    return extent

  if style.width.unit == Unit.pixels:
    return vec2(style.width.amount, style.width.amount * extent.y / extent.x)

  if style.height.unit == Unit.pixels:
    return vec2(style.height.amount * extent.x / extent.y, style.height.amount)

  extent


proc keepRatio(ui: var Ui; node: int; image: Image) =
  let style = ui.nodes[node].style

  if style.aspectRatio.isNone:
    ui.nodes[node].style.aspectRatio = aspectRatio(image.width / image.height).ratio

  if style.width == auto and style.height == auto:
    ui.nodes[node].style.width = image.width.float32.pixels


proc isPercent(length: Length): bool =
  length.unit == Unit.percent


proc fitImage(ui: var Ui; node: int; image: Image) =
  let style = ui.nodes[node].style

  if style.aspectRatio.isSome or style.width.isPercent or style.height.isPercent:
    ui.keepRatio(node, image)
    return

  let size = style.naturalSize(image)

  if style.width == auto:
    ui.nodes[node].style.width = size.x.pixels

  if style.height == auto:
    ui.nodes[node].style.height = size.y.pixels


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
