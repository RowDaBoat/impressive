{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/options
import vmath
import chroma
import text
import image
import transform

type
  Class* = distinct Hash

  Unit* {.pure.} = enum
    auto, pixels, percent

  Length* = object
    amount*: float32
    unit*: Unit

  Radii* = object
    topLeft*, topRight*, bottomRight*, bottomLeft*: float32

  Sides* = object
    top*, right*, bottom*, left*: float32

  Direction* = enum
    row, column

  Justify* = enum
    start, center, finish, spaceBetween, spaceAround, spaceEvenly

  Align* = enum
    inherit, start, center, finish, stretch

  TextAlign* {.pure.} = enum
    auto, left, center, right

  Overflow* = enum
    spill, clip, fit, scroll, scrollAlways, scrollHidden

  Fill* = enum
    stretch, tile

  Fit* = enum
    fill, contain, cover

  MouseCursor* = enum
    arrowCursor, horizontalCursor, verticalCursor, diagonalCursor, antiDiagonalCursor, textCursor, pointerCursor,
    crosshairCursor, moveCursor, notAllowedCursor, hiddenCursor

  Dash* = object
    length*: float32
    spacing*: float32
    roundness*: float32 = 1

  BackgroundImage* = object
    image*: ImageId
    slices*: Sides
    tint*: Color = color(1, 1, 1, 1)
    fill*: Fill = Fill.stretch

  Gradient* = object
    corners*: bool
    direction*: Direction
    colors*: seq[Color]

  Shadow* = object
    offset*: Vec2
    blur*: float32
    color*: Color = color(0, 0, 0, 0)

  BackdropBlur* = object
    blur*: float32
    offset*: Vec2

  Anchoring* = object
    point*: Vec2
    pivot*: Vec2
    offset*: Vec2

  PropertyKind* {.pure.} = enum
    background, backgroundImage, gradient, width, height, radius, textColor, font, fontSize,
    minWidth, maxWidth, minHeight, maxHeight, minSize, aspectRatio,
    padding, margin, border, borderColor, borderDash, outline, outlineColor, outlineOffset,
    boxShadow, innerBoxShadow, contentShadow, innerContentShadow, feather, contentFeather,
    direction, justify, align, alignSelf, gap, grow, shrink, overflow, horizontalOverflow, verticalOverflow,
    wrap, maxLines, ellipsis, textAlign, lineHeight,
    stroke, strokeWidth, dash, tint, fit, zOrder, opacity, blur, backdropBlur,
    backdropMask, transform, transformOrigin, disable,
    clickThrough, selectable, overlap, anchored, resizable, movable, modal, reorderable, focusable, trapFocus,
    dynamic, autoLink, underline, language, cursor,
    hover, active, focus, disabled, checked, front, selected, dragged, dropTarget

  Property* = object
    case kind*: PropertyKind
    of PropertyKind.background, PropertyKind.textColor, PropertyKind.borderColor,
       PropertyKind.outlineColor, PropertyKind.stroke, PropertyKind.tint:
      value*: Color
    of PropertyKind.width, PropertyKind.height,
       PropertyKind.minWidth, PropertyKind.maxWidth, PropertyKind.minHeight, PropertyKind.maxHeight,
       PropertyKind.lineHeight:
      size*: Length
    of PropertyKind.aspectRatio:
      ratio*: Option[float32]
    of PropertyKind.fontSize, PropertyKind.border, PropertyKind.minSize, PropertyKind.gap,
       PropertyKind.grow, PropertyKind.shrink, PropertyKind.strokeWidth, PropertyKind.outline,
       PropertyKind.outlineOffset, PropertyKind.underline, PropertyKind.opacity, PropertyKind.blur:
      length*: float32
    of PropertyKind.backdropBlur:
      backdropBlur*: BackdropBlur
    of PropertyKind.backdropMask:
      mask*: ImageId
    of PropertyKind.radius:
      radii*: Radii
    of PropertyKind.font:
      font*: FontId
    of PropertyKind.padding, PropertyKind.margin, PropertyKind.feather, PropertyKind.contentFeather:
      sides*: Sides
    of PropertyKind.direction:
      direction*: Direction
    of PropertyKind.justify:
      justify*: Justify
    of PropertyKind.align, PropertyKind.alignSelf:
      align*: Align
    of PropertyKind.overflow, PropertyKind.horizontalOverflow, PropertyKind.verticalOverflow:
      overflow*: Overflow
    of PropertyKind.textAlign:
      textAlign*: TextAlign
    of PropertyKind.fit:
      fit*: Fit
    of PropertyKind.backgroundImage:
      backgroundImage*: BackgroundImage
    of PropertyKind.gradient:
      gradient*: Gradient
    of PropertyKind.boxShadow, PropertyKind.innerBoxShadow,
       PropertyKind.contentShadow, PropertyKind.innerContentShadow:
      shadow*: Shadow
    of PropertyKind.wrap, PropertyKind.ellipsis, PropertyKind.disable, PropertyKind.clickThrough,
       PropertyKind.selectable, PropertyKind.overlap, PropertyKind.resizable, PropertyKind.movable,
       PropertyKind.modal, PropertyKind.reorderable, PropertyKind.focusable,
       PropertyKind.trapFocus, PropertyKind.autoLink, PropertyKind.dynamic:
      enabled*: bool
    of PropertyKind.maxLines, PropertyKind.zOrder:
      count*: int
    of PropertyKind.dash, PropertyKind.borderDash:
      dash*: Dash
    of PropertyKind.transform:
      matrix*: Mat3
    of PropertyKind.transformOrigin:
      fraction*: Vec2
    of PropertyKind.anchored:
      anchoring*: Option[Anchoring]
    of PropertyKind.language:
      name*: string
    of PropertyKind.cursor:
      shape*: Option[MouseCursor]
    of PropertyKind.hover, PropertyKind.active, PropertyKind.focus,
       PropertyKind.disabled, PropertyKind.checked, PropertyKind.front, PropertyKind.selected,
       PropertyKind.dragged, PropertyKind.dropTarget:
      properties*: seq[Property]

  ComputedStyle* = object
    background*: Color = color(0, 0, 0, 0)
    backgroundSet*: bool
    backgroundImage*: BackgroundImage
    gradient*: Gradient
    width*, height*: Length
    minWidth*, maxWidth*, minHeight*, maxHeight*: Length
    minSize*: float32
    aspectRatio*: Option[float32]
    radius*: Radii
    textColor*: Color = color(1, 1, 1, 1)
    font*: FontId
    fontSize*: float32 = 16
    padding*, margin*: Sides
    border*: float32
    borderColor*: Color = color(0, 0, 0, 0)
    borderDash*: Dash
    outline*: float32
    outlineColor*: Color = color(0, 0, 0, 0)
    outlineOffset*: float32
    boxShadow*: Shadow
    innerBoxShadow*: Shadow
    contentShadow*: Shadow
    innerContentShadow*: Shadow
    feather*: Sides
    contentFeather*: Sides
    direction*: Direction = row
    justify*: Justify = Justify.start
    align*: Align = stretch
    alignSelf*: Align = inherit
    gap*: float32
    grow*: float32
    shrink*: float32
    horizontalOverflow*, verticalOverflow*: Overflow = spill
    fit*: Fit = fill
    wrap*: bool
    maxLines*: int
    ellipsis*: bool = true
    textAlign*: TextAlign
    lineHeight*: Length
    stroke*: Color = color(1, 1, 1, 1)
    tint*: Color = color(1, 1, 1, 1)
    strokeWidth*: float32 = 1
    dash*: Dash
    zOrder*: int
    opacity*: float32 = 1
    blur*: float32
    backdropBlur*: BackdropBlur
    backdropMask*: ImageId
    transform*: Mat3 = mat3()
    transformOrigin*: Vec2 = vec2(0.5, 0.5)
    disabled*: bool
    clickThrough*: bool
    selectable*: bool
    overlap*: bool
    anchored*: Option[Anchoring]
    resizable*: bool = true
    movable*: bool = true
    modal*: bool
    reorderable*: bool
    focusable*: bool
    trapFocus*: bool
    dynamic*: bool
    autoLink*: bool
    underline*: float32
    language*: string
    cursor*: Option[MouseCursor]


proc `==`*(a, b: Class): bool {.borrow.}


proc hash*(class: Class): Hash {.borrow.}


proc class*(name: static string): Class =
  Class(hash(name))

const
  boxClass* = class("box")
  textClass* = class("text")
  linkClass* = class("link")
  buttonClass* = class("button")
  iconButtonClass* = class("iconButton")
  widgetIconClass* = class("widgetIcon")
  imageClass* = class("image")
  progressClass* = class("progress")
  widgetLabelClass* = class("widgetLabel")
  sliderClass* = class("slider")
  checkboxClass* = class("checkbox")
  radioClass* = class("radio")
  scrollbarClass* = class("scrollbar")
  scrollBoxClass* = class("scrollBox")
  scrollBarRowClass* = class("scrollBarRow")
  widgetThumbClass* = class("widgetThumb")
  widgetBodyClass* = class("widgetBody")
  widgetViewportClass* = class("widgetViewport")
  widgetCornerClass* = class("widgetCorner")
  widgetBoxClass* = class("widgetBox")
  widgetMarkClass* = class("widgetMark")
  widgetCheckClass* = class("widgetCheck")
  widgetDotClass* = class("widgetDot")
  widgetFillClass* = class("widgetFill")
  widgetKnobClass* = class("widgetKnob")
  widgetRestClass* = class("widgetRest")
  widgetTrackClass* = class("widgetTrack")
  widgetVerticalClass* = class("widgetVertical")
  windowFrameClass* = class("windowFrame")
  windowClass* = class("window")
  windowTitleClass* = class("windowTitle")
  windowCaptionClass* = class("windowCaption")
  windowButtonClass* = class("windowButton")
  windowCollapseClass* = class("windowCollapse")
  windowCloseClass* = class("windowClose")
  windowBodyClass* = class("windowBody")
  tabsClass* = class("tabs")
  tabStripClass* = class("tabStrip")
  tabClass* = class("tab")
  tabLabelClass* = class("tabLabel")
  tabCloseClass* = class("tabClose")
  tabPanelClass* = class("tabPanel")
  tabContentClass* = class("tabContent")
  dockSpaceClass* = class("dockSpace")
  dockSplitClass* = class("dockSplit")
  dockSplitterClass* = class("dockSplitter")
  dockLeafClass* = class("dockLeaf")
  dockTabClass* = class("dockTab")
  dockCentralClass* = class("dockCentral")
  dockGapClass* = class("dockGap")
  dockEdgeClass* = class("dockEdge")
  dockAlignedClass* = class("dockAligned")
  dockGlowClass* = class("dockGlow")
  dockTargetClass* = class("dockTarget")
  dockMarkerClass* = class("dockMarker")
  dockGhostClass* = class("dockGhost")
  textInputClass* = class("textInput")
  textAreaClass* = class("textArea")
  widgetTextClass* = class("widgetText")
  widgetPlaceholderClass* = class("widgetPlaceholder")
  widgetSelectionClass* = class("widgetSelection")
  widgetCaretClass* = class("widgetCaret")
  dropdownClass* = class("dropdown")
  dropdownLabelClass* = class("dropdownLabel")
  dropdownArrowClass* = class("dropdownArrow")
  dropdownListClass* = class("dropdownList")
  dropdownOptionClass* = class("dropdownOption")
  tooltipClass* = class("tooltip")
  tooltipLabelClass* = class("tooltipLabel")
  modalClass* = class("modal")
  modalBackdropClass* = class("modalBackdrop")
  popupClass* = class("popup")
  colorButtonClass* = class("colorButton")
  colorSwatchClass* = class("colorSwatch")
  colorPickerClass* = class("colorPicker")
  colorFieldClass* = class("colorField")
  colorHueClass* = class("colorHue")
  colorAlphaClass* = class("colorAlpha")
  colorHandleClass* = class("colorHandle")
  colorHexClass* = class("colorHex")
  colorChannelClass* = class("colorChannel")
  colorChannelBarClass* = class("colorChannelBar")
  colorChannelValueClass* = class("colorChannelValue")
  collapsingHeaderClass* = class("collapsingHeader")
  collapsingBarClass* = class("collapsingBar")
  collapsingBodyClass* = class("collapsingBody")
  menuBarClass* = class("menuBar")
  menuTitleClass* = class("menuTitle")
  menuListClass* = class("menuList")
  menuItemClass* = class("menuItem")
  menuMarkClass* = class("menuMark")
  menuShortcutClass* = class("menuShortcut")
  menuArrowClass* = class("menuArrow")
  separatorClass* = class("separator")
  separatorLineClass* = class("separatorLine")
  listClass* = class("list")
  selectableClass* = class("selectable")
  dragPreviewClass* = class("dragPreview")
  dropMarkerClass* = class("dropMarker")
  numberInputClass* = class("numberInput")
  numberInvalidClass* = class("numberInvalid")
  dragInputClass* = class("dragInput")
  vectorInputClass* = class("vectorInput")
  componentClass* = class("component")
  componentAccentClass* = class("componentAccent")
  componentXClass* = class("componentX")
  componentYClass* = class("componentY")
  componentZClass* = class("componentZ")
  componentWClass* = class("componentW")
  fillInputClass* = class("fillInput")
  fillBarClass* = class("fillBar")
  fillPositiveClass* = class("fillPositive")
  fillNegativeClass* = class("fillNegative")
  matrixInputClass* = class("matrixInput")
  matrixRowClass* = class("matrixRow")
  stepperClass* = class("stepper")
  stepperButtonClass* = class("stepperButton")
  chipInputClass* = class("chipInput")
  chipListClass* = class("chipList")
  chipItemClass* = class("chipItem")
  chipLabelClass* = class("chipLabel")
  chipCloseClass* = class("chipClose")
  auto* = Length()


proc pixels*(amount: float32): Length {.inline.} =
  Length(unit: Unit.pixels, amount: max(amount, 0))


proc percent*(amount: float32): Length =
  Length(unit: Unit.percent, amount: amount)


proc pixelsOr*(length: Length; fallback: float32): float32 {.inline.} =
  if length.unit == Unit.pixels: length.amount else: fallback


proc fraction(length: Length): float32 =
  doAssert length.unit == Unit.percent, "expected a percentage"
  length.amount / 100


proc vec2*(x, y: Length): Vec2 =
  vmath.vec2(x.fraction, y.fraction)


proc sides(top, right, bottom, left: float32): Sides =
  Sides(top: top, right: right, bottom: bottom, left: left)


proc background*(color: Color): Property =
  Property(kind: PropertyKind.background, value: color)


proc slices*(all: float32): Sides =
  sides(all, all, all, all)


proc slices*(vertical, horizontal: float32): Sides =
  sides(vertical, horizontal, vertical, horizontal)


proc slices*(top, right, bottom, left: float32): Sides =
  sides(top, right, bottom, left)


proc backgroundImage*(image: Image; slices: Sides; tint = color(1, 1, 1, 1); fill = Fill.stretch): Property =
  Property(
    kind: PropertyKind.backgroundImage,
    backgroundImage: BackgroundImage(image: image.id, slices: slices, tint: tint, fill: fill)
  )


proc gradient*(direction: Direction; colors: openArray[Color]): Property =
  Property(kind: PropertyKind.gradient, gradient: Gradient(direction: direction, colors: @colors))


proc gradient*(topLeft, topRight, bottomRight, bottomLeft: Color): Property =
  Property(
    kind: PropertyKind.gradient,
    gradient: Gradient(corners: true, colors: @[topLeft, topRight, bottomRight, bottomLeft])
  )


proc textColor*(color: Color): Property =
  Property(kind: PropertyKind.textColor, value: color)


proc font*(font: Font): Property =
  Property(kind: PropertyKind.font, font: font.id)


proc fontSize*(size: float32): Property =
  Property(kind: PropertyKind.fontSize, length: size)


proc width*(length: Length): Property =
  Property(kind: PropertyKind.width, size: length)


proc width*(length: float32): Property =
  width(length.pixels)


proc height*(length: Length): Property =
  Property(kind: PropertyKind.height, size: length)


proc height*(length: float32): Property =
  height(length.pixels)


proc minWidth*(length: Length): Property =
  Property(kind: PropertyKind.minWidth, size: length)


proc minWidth*(length: float32): Property =
  minWidth(length.pixels)


proc maxWidth*(length: Length): Property =
  Property(kind: PropertyKind.maxWidth, size: length)


proc maxWidth*(length: float32): Property =
  maxWidth(length.pixels)


proc minHeight*(length: Length): Property =
  Property(kind: PropertyKind.minHeight, size: length)


proc minHeight*(length: float32): Property =
  minHeight(length.pixels)


proc maxHeight*(length: Length): Property =
  Property(kind: PropertyKind.maxHeight, size: length)


proc maxHeight*(length: float32): Property =
  maxHeight(length.pixels)


proc minSize*(length: float32): Property =
  Property(kind: PropertyKind.minSize, length: length)


proc aspectRatio*(ratio: float32): Property =
  let valid = ratio > 0 and ratio < Inf
  Property(kind: PropertyKind.aspectRatio, ratio: if valid: some(ratio) else: none(float32))


proc aspectRatio*(length: Length): Property =
  doAssert length == auto, "expected a ratio or auto"
  Property(kind: PropertyKind.aspectRatio, ratio: none(float32))


proc radius*(all: float32): Property =
  Property(kind: PropertyKind.radius, radii: Radii(topLeft: all, topRight: all, bottomRight: all, bottomLeft: all))


proc radius*(topLeft, topRight, bottomRight, bottomLeft: float32): Property =
  Property(
    kind: PropertyKind.radius,
    radii: Radii(topLeft: topLeft, topRight: topRight, bottomRight: bottomRight, bottomLeft: bottomLeft)
  )


proc padding*(all: float32): Property =
  Property(kind: PropertyKind.padding, sides: sides(all, all, all, all))


proc padding*(vertical, horizontal: float32): Property =
  Property(kind: PropertyKind.padding, sides: sides(vertical, horizontal, vertical, horizontal))


proc padding*(top, right, bottom, left: float32): Property =
  Property(kind: PropertyKind.padding, sides: sides(top, right, bottom, left))


proc margin*(all: float32): Property =
  Property(kind: PropertyKind.margin, sides: sides(all, all, all, all))


proc margin*(vertical, horizontal: float32): Property =
  Property(kind: PropertyKind.margin, sides: sides(vertical, horizontal, vertical, horizontal))


proc margin*(top, right, bottom, left: float32): Property =
  Property(kind: PropertyKind.margin, sides: sides(top, right, bottom, left))


proc border*(width: float32): Property =
  Property(kind: PropertyKind.border, length: width)


proc borderColor*(color: Color): Property =
  Property(kind: PropertyKind.borderColor, value: color)


proc direction*(direction: Direction): Property =
  Property(kind: PropertyKind.direction, direction: direction)


proc justify*(justify: Justify): Property =
  Property(kind: PropertyKind.justify, justify: justify)


proc align*(align: Align): Property =
  Property(kind: PropertyKind.align, align: align)


proc alignSelf*(align: Align): Property =
  Property(kind: PropertyKind.alignSelf, align: align)


proc gap*(length: float32): Property =
  Property(kind: PropertyKind.gap, length: length)


proc grow*(factor: float32): Property =
  Property(kind: PropertyKind.grow, length: factor)


proc shrink*(factor: float32): Property =
  Property(kind: PropertyKind.shrink, length: factor)


proc overflow*(both: Overflow): Property =
  Property(kind: PropertyKind.overflow, overflow: both)


proc horizontalOverflow*(overflow: Overflow): Property =
  Property(kind: PropertyKind.horizontalOverflow, overflow: overflow)


proc verticalOverflow*(overflow: Overflow): Property =
  Property(kind: PropertyKind.verticalOverflow, overflow: overflow)


proc clips*(overflow: Overflow): bool =
  overflow != spill


proc scrolls*(overflow: Overflow): bool =
  overflow in {scroll, scrollAlways, scrollHidden}


proc fit*(fit: Fit): Property =
  Property(kind: PropertyKind.fit, fit: fit)


proc wrap*(enabled: bool): Property =
  Property(kind: PropertyKind.wrap, enabled: enabled)


proc maxLines*(count: int): Property =
  Property(kind: PropertyKind.maxLines, count: count)


proc ellipsis*(enabled: bool): Property =
  Property(kind: PropertyKind.ellipsis, enabled: enabled)


proc textAlign*(textAlign: TextAlign): Property =
  Property(kind: PropertyKind.textAlign, textAlign: textAlign)


proc lineHeight*(length: Length): Property =
  Property(kind: PropertyKind.lineHeight, size: length)


proc lineHeight*(length: float32): Property =
  lineHeight(length.pixels)


proc disabled*(enabled: bool): Property =
  Property(kind: PropertyKind.disable, enabled: enabled)


proc clickThrough*(enabled: bool): Property =
  Property(kind: PropertyKind.clickThrough, enabled: enabled)


proc selectable*(enabled: bool): Property =
  Property(kind: PropertyKind.selectable, enabled: enabled)


proc overlap*(enabled: bool): Property =
  Property(kind: PropertyKind.overlap, enabled: enabled)


proc anchored*(point: Vec2; pivot = point; offset = vec2(0, 0)): Property =
  Property(kind: PropertyKind.anchored, anchoring: some(Anchoring(point: point, pivot: pivot, offset: offset)))


proc anchored*(length: Length): Property =
  doAssert length == auto, "expected a point or auto"
  Property(kind: PropertyKind.anchored, anchoring: none(Anchoring))


proc language*(name: string): Property =
  Property(kind: PropertyKind.language, name: name)


proc cursor*(shape: MouseCursor): Property =
  Property(kind: PropertyKind.cursor, shape: some(shape))


proc cursor*(length: Length): Property =
  doAssert length == auto, "expected a cursor or auto"
  Property(kind: PropertyKind.cursor, shape: none(MouseCursor))


proc zOrder*(order: int): Property =
  Property(kind: PropertyKind.zOrder, count: order)


proc opacity*(amount: float32): Property =
  Property(kind: PropertyKind.opacity, length: amount)


proc blur*(amount: float32): Property =
  Property(kind: PropertyKind.blur, length: max(amount, 0))


proc backdropBlur*(blur: float32; offset = vec2(0, 0)): Property =
  Property(kind: PropertyKind.backdropBlur, backdropBlur: BackdropBlur(blur: max(blur, 0), offset: offset))


proc backdropMask*(image: Image): Property =
  Property(kind: PropertyKind.backdropMask, mask: image.id)


proc transform*(matrix: Mat3): Property =
  Property(kind: PropertyKind.transform, matrix: matrix)


proc transform*(matrix: Mat4): Property =
  transform(matrix.flattened)


proc transformOrigin*(x, y: float32): Property =
  Property(kind: PropertyKind.transformOrigin, fraction: vec2(x, y))


proc transformOrigin*(x, y: Length): Property =
  transformOrigin(x.fraction, y.fraction)


proc stroke*(color: Color): Property =
  Property(kind: PropertyKind.stroke, value: color)


proc tint*(color: Color): Property =
  Property(kind: PropertyKind.tint, value: color)


proc strokeWidth*(width: float32): Property =
  Property(kind: PropertyKind.strokeWidth, length: width)


proc dashOf(length, spacing, roundness: float32): Dash =
  Dash(length: max(length, 0), spacing: spacing, roundness: clamp(roundness, 0, 1))


proc dash*(length, spacing: float32; roundness = 1'f32): Property =
  Property(kind: PropertyKind.dash, dash: dashOf(length, spacing, roundness))


proc borderDash*(length, spacing: float32; roundness = 1'f32): Property =
  Property(kind: PropertyKind.borderDash, dash: dashOf(length, spacing, roundness))


proc hover*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.hover, properties: @properties)


proc active*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.active, properties: @properties)


proc focus*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.focus, properties: @properties)


proc disabled*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.disabled, properties: @properties)


proc checked*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.checked, properties: @properties)


proc front*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.front, properties: @properties)


proc selected*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.selected, properties: @properties)


proc dragged*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.dragged, properties: @properties)


proc dropTarget*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.dropTarget, properties: @properties)


proc resizable*(enabled: bool): Property =
  Property(kind: PropertyKind.resizable, enabled: enabled)


proc movable*(enabled: bool): Property =
  Property(kind: PropertyKind.movable, enabled: enabled)


proc modal*(enabled: bool): Property =
  Property(kind: PropertyKind.modal, enabled: enabled)


proc reorderable*(enabled: bool): Property =
  Property(kind: PropertyKind.reorderable, enabled: enabled)


proc outline*(width: float32): Property =
  Property(kind: PropertyKind.outline, length: width)


proc outlineColor*(color: Color): Property =
  Property(kind: PropertyKind.outlineColor, value: color)


proc outlineOffset*(offset: float32): Property =
  Property(kind: PropertyKind.outlineOffset, length: offset)


proc boxShadow*(offset: Vec2; blur: float32; color: Color): Property =
  Property(kind: PropertyKind.boxShadow, shadow: Shadow(offset: offset, blur: max(blur, 0), color: color))


proc innerBoxShadow*(offset: Vec2; blur: float32; color: Color): Property =
  Property(kind: PropertyKind.innerBoxShadow, shadow: Shadow(offset: offset, blur: max(blur, 0), color: color))


proc contentShadow*(offset: Vec2; blur: float32; color: Color): Property =
  Property(kind: PropertyKind.contentShadow, shadow: Shadow(offset: offset, blur: max(blur, 0), color: color))


proc innerContentShadow*(offset: Vec2; blur: float32; color: Color): Property =
  Property(kind: PropertyKind.innerContentShadow, shadow: Shadow(offset: offset, blur: max(blur, 0), color: color))


proc fadeSides(top, right, bottom, left: float32): Sides =
  sides(max(top, 0), max(right, 0), max(bottom, 0), max(left, 0))


proc feather*(all: float32): Property =
  Property(kind: PropertyKind.feather, sides: fadeSides(all, all, all, all))


proc feather*(vertical, horizontal: float32): Property =
  Property(kind: PropertyKind.feather, sides: fadeSides(vertical, horizontal, vertical, horizontal))


proc feather*(top, right, bottom, left: float32): Property =
  Property(kind: PropertyKind.feather, sides: fadeSides(top, right, bottom, left))


proc contentFeather*(all: float32): Property =
  Property(kind: PropertyKind.contentFeather, sides: fadeSides(all, all, all, all))


proc contentFeather*(vertical, horizontal: float32): Property =
  Property(kind: PropertyKind.contentFeather, sides: fadeSides(vertical, horizontal, vertical, horizontal))


proc contentFeather*(top, right, bottom, left: float32): Property =
  Property(kind: PropertyKind.contentFeather, sides: fadeSides(top, right, bottom, left))


proc focusable*(enabled: bool): Property =
  Property(kind: PropertyKind.focusable, enabled: enabled)


proc dynamic*(enabled: bool): Property =
  Property(kind: PropertyKind.dynamic, enabled: enabled)


proc trapFocus*(enabled: bool): Property =
  Property(kind: PropertyKind.trapFocus, enabled: enabled)


proc autoLink*(enabled: bool): Property =
  Property(kind: PropertyKind.autoLink, enabled: enabled)


proc underline*(thickness: float32): Property =
  Property(kind: PropertyKind.underline, length: thickness)


proc apply*(computed: var ComputedStyle; properties: openArray[Property]) =
  for property in properties:
    case property.kind
    of PropertyKind.background:
      computed.background = property.value
      computed.backgroundSet = true
    of PropertyKind.textColor: computed.textColor = property.value
    of PropertyKind.borderColor: computed.borderColor = property.value
    of PropertyKind.font: computed.font = property.font
    of PropertyKind.fontSize: computed.fontSize = property.length
    of PropertyKind.width: computed.width = property.size
    of PropertyKind.height: computed.height = property.size
    of PropertyKind.minWidth: computed.minWidth = property.size
    of PropertyKind.maxWidth: computed.maxWidth = property.size
    of PropertyKind.minHeight: computed.minHeight = property.size
    of PropertyKind.maxHeight: computed.maxHeight = property.size
    of PropertyKind.minSize: computed.minSize = property.length
    of PropertyKind.aspectRatio: computed.aspectRatio = property.ratio
    of PropertyKind.radius: computed.radius = property.radii
    of PropertyKind.padding: computed.padding = property.sides
    of PropertyKind.margin: computed.margin = property.sides
    of PropertyKind.border: computed.border = property.length
    of PropertyKind.outline: computed.outline = property.length
    of PropertyKind.outlineColor: computed.outlineColor = property.value
    of PropertyKind.outlineOffset: computed.outlineOffset = property.length
    of PropertyKind.boxShadow: computed.boxShadow = property.shadow
    of PropertyKind.innerBoxShadow: computed.innerBoxShadow = property.shadow
    of PropertyKind.contentShadow: computed.contentShadow = property.shadow
    of PropertyKind.innerContentShadow: computed.innerContentShadow = property.shadow
    of PropertyKind.feather: computed.feather = property.sides
    of PropertyKind.contentFeather: computed.contentFeather = property.sides
    of PropertyKind.direction: computed.direction = property.direction
    of PropertyKind.justify: computed.justify = property.justify
    of PropertyKind.align: computed.align = property.align
    of PropertyKind.alignSelf: computed.alignSelf = property.align
    of PropertyKind.gap: computed.gap = property.length
    of PropertyKind.grow: computed.grow = property.length
    of PropertyKind.shrink: computed.shrink = property.length
    of PropertyKind.overflow:
      computed.horizontalOverflow = property.overflow
      computed.verticalOverflow = property.overflow
    of PropertyKind.horizontalOverflow: computed.horizontalOverflow = property.overflow
    of PropertyKind.verticalOverflow: computed.verticalOverflow = property.overflow
    of PropertyKind.fit: computed.fit = property.fit
    of PropertyKind.backgroundImage: computed.backgroundImage = property.backgroundImage
    of PropertyKind.gradient: computed.gradient = property.gradient
    of PropertyKind.wrap: computed.wrap = property.enabled
    of PropertyKind.maxLines: computed.maxLines = property.count
    of PropertyKind.ellipsis: computed.ellipsis = property.enabled
    of PropertyKind.textAlign: computed.textAlign = property.textAlign
    of PropertyKind.lineHeight: computed.lineHeight = property.size
    of PropertyKind.stroke: computed.stroke = property.value
    of PropertyKind.tint: computed.tint = property.value
    of PropertyKind.strokeWidth: computed.strokeWidth = property.length
    of PropertyKind.dash: computed.dash = property.dash
    of PropertyKind.borderDash: computed.borderDash = property.dash
    of PropertyKind.zOrder: computed.zOrder = property.count
    of PropertyKind.opacity: computed.opacity = property.length
    of PropertyKind.blur: computed.blur = property.length
    of PropertyKind.backdropBlur: computed.backdropBlur = property.backdropBlur
    of PropertyKind.backdropMask: computed.backdropMask = property.mask
    of PropertyKind.transform: computed.transform = property.matrix
    of PropertyKind.transformOrigin: computed.transformOrigin = property.fraction
    of PropertyKind.disable: computed.disabled = property.enabled
    of PropertyKind.clickThrough: computed.clickThrough = property.enabled
    of PropertyKind.selectable: computed.selectable = property.enabled
    of PropertyKind.overlap: computed.overlap = property.enabled
    of PropertyKind.anchored: computed.anchored = property.anchoring
    of PropertyKind.resizable: computed.resizable = property.enabled
    of PropertyKind.movable: computed.movable = property.enabled
    of PropertyKind.modal: computed.modal = property.enabled
    of PropertyKind.reorderable: computed.reorderable = property.enabled
    of PropertyKind.focusable: computed.focusable = property.enabled
    of PropertyKind.trapFocus: computed.trapFocus = property.enabled
    of PropertyKind.dynamic: computed.dynamic = property.enabled
    of PropertyKind.autoLink: computed.autoLink = property.enabled
    of PropertyKind.underline: computed.underline = property.length
    of PropertyKind.language: computed.language = property.name
    of PropertyKind.cursor: computed.cursor = property.shape
    of PropertyKind.hover, PropertyKind.active, PropertyKind.focus,
       PropertyKind.disabled, PropertyKind.checked, PropertyKind.front, PropertyKind.selected,
       PropertyKind.dragged, PropertyKind.dropTarget: discard


proc applyState*(computed: var ComputedStyle; properties: openArray[Property]; kind: PropertyKind) =
  for property in properties:
    if property.kind == kind:
      computed.apply(property.properties)


proc compute*(properties: openArray[Property]; hovered = false; pressed = false; disabled = false): ComputedStyle =
  result = ComputedStyle()
  result.apply(properties)

  if hovered:
    result.applyState(properties, PropertyKind.hover)

  if pressed:
    result.applyState(properties, PropertyKind.active)

  if disabled:
    result.applyState(properties, PropertyKind.disabled)


{.pop.}
