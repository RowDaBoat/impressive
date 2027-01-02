{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/math
import std/strutils
import std/sequtils
import std/tables
import std/browsers
import std/os
import std/monotimes
from std/times import inNanoseconds
import nglfw
import opengl
import impressive
import impressive/renderers/gl
import impressive/platforms/glfw
import waves
import cube

const
  sans = font(staticRead("fonts/Roboto-Medium.ttf"), 12, 14, 16, 32, 48, 80, 144)
  mono = font(staticRead("fonts/JetBrainsMono-Regular.ttf"), 12, 13, 16, 24)
  karla = font(staticRead("fonts/Karla-Regular.ttf"), 18, 24)
  proggy = font(staticRead("fonts/ProggyClean.ttf"), 13)
  twemoji = font(staticRead("fonts/TwemojiMozilla.ttf"))


proc framePixels(size, edge: int): seq[ColorRGBA] =
  for y in 0 ..< size:
    for x in 0 ..< size:
      let inset = min(min(x, y), min(size - 1 - x, size - 1 - y))
      result.add:
        if inset == 0: rgba(20, 24, 32, 255)
        elif inset < edge: rgba(90, 150, 255, 255)
        elif inset == edge: rgba(20, 24, 32, 255)
        elif (x div 4 + y div 4) mod 2 == 0: rgba(40, 46, 60, 255)
        else: rgba(48, 56, 72, 255)


proc ribbonPixels(width, height, cap: int): seq[ColorRGBA] =
  for y in 0 ..< height:
    for x in 0 ..< width:
      let edge = x == 0 or y == 0 or x == width - 1 or y == height - 1
      let inCap = x < cap or x >= width - cap
      result.add:
        if edge: rgba(20, 24, 32, 255)
        elif inCap and (x + y) mod 6 < 3: rgba(220, 80, 80, 255)
        elif inCap: rgba(170, 50, 50, 255)
        elif y < 4 or y >= height - 4: rgba(240, 200, 90, 255)
        else: rgba(60, 40, 30, 255)

const
  ringSize = 128
  iconSize = 64
  iconSamples = 4


proc rowHits(x, y, size, sampleY: int; inside: proc (x, y: float32): bool {.nimcall.}): int =
  let pointY = (y.float32 + (sampleY.float32 + 0.5) / iconSamples) / size.float32

  for sampleX in 0 ..< iconSamples:
    let pointX = (x.float32 + (sampleX.float32 + 0.5) / iconSamples) / size.float32

    if inside(pointX, pointY):
      inc result


proc coverage(x, y, size: int; inside: proc (x, y: float32): bool {.nimcall.}): uint8 =
  var hits = 0

  for sampleY in 0 ..< iconSamples:
    hits += rowHits(x, y, size, sampleY, inside)

  uint8(hits * 255 div (iconSamples * iconSamples))


proc iconPixels(size: int; inside: proc (x, y: float32): bool {.nimcall.}): seq[ColorRGBA] =
  for y in 0 ..< size:
    for x in 0 ..< size:
      result.add rgba(255, 255, 255, coverage(x, y, size, inside))


proc plusShape(x, y: float32): bool =
  let horizontal = abs(y - 0.5) < 0.1 and abs(x - 0.5) < 0.38
  let vertical = abs(x - 0.5) < 0.1 and abs(y - 0.5) < 0.38
  horizontal or vertical


proc playShape(x, y: float32): bool =
  x > 0.25 and x < 0.8 and abs(y - 0.5) < (0.8 - x) * 0.75


proc ringShape(x, y: float32): bool =
  let distance = hypot(x - 0.5, y - 0.5)
  distance > 0.24 and distance < 0.48


proc coverPixels(width, height: int): seq[ColorRGBA] =
  for y in 0 ..< height:
    for x in 0 ..< width:
      let horizontal = x / (width - 1)
      let vertical = y / (height - 1)
      let distance = hypot(horizontal - 0.5, (vertical - 0.5) * height.float / width.float)
      let sun = distance < 0.18
      result.add:
        if sun: rgba(255, 210, 90, 255)
        else: rgba(uint8(40 + 160 * horizontal), uint8(60 + 60 * vertical), uint8(200 - 120 * vertical), 255)


const
  panel = image(24, 24, framePixels(24, 6))
  ribbon = image(48, 16, ribbonPixels(48, 16, 20))
  plusIcon = image(iconSize, iconSize, iconPixels(iconSize, plusShape))
  playIcon = image(iconSize, iconSize, iconPixels(iconSize, playShape))
  cover = image(240, 160, coverPixels(240, 160))
  ring = image(ringSize, ringSize, iconPixels(ringSize, ringShape))
  liveSize = 256

let liveView = nativeImage(liveSize, liveSize, flipped = true)
let sceneView = nativeImage(1, 1, flipped = true)
let sceneDepth = nativeImage(1, 1, flipped = true)

const
  app = class("app")
  foldout = class("foldout")
  sectionScroll = class("sectionScroll")
  sectionContent = class("sectionContent")
  page = class("page")
  header = class("header")
  title = class("title")
  subtitle = class("subtitle")
  group = class("group")
  card = class("card")
  cardTitle = class("cardTitle")
  label = class("label")
  caption = class("caption")
  sample = class("sample")
  swatch = class("swatch")
  frosted = class("frosted")
  secret = class("secret")
  paper = class("paper")
  outline = class("outline")
  filled = class("filled")
  nest = class("nest")
  track = class("track")
  chip = class("chip")
  marker = class("marker")
  stack = class("stack")
  bar = class("bar")
  primary = class("primary")
  canvas = class("canvas")
  node = class("node")
  wire = class("wire")
  guide = class("guide")
  dotted = class("dotted")
  dashed = class("dashed")
  pill = class("pill")
  danger = class("danger")
  secondary = class("secondary")
  viewport = class("viewport")
  item = class("item")
  paragraph = class("paragraph")
  narrow = class("narrow")
  sliced = class("sliced")
  tiled = class("tiled")
  banner = class("banner")
  large = class("large")
  picture = class("picture")
  clipFrame = class("clipFrame")
  comboList = class("comboList")
  volumePopup = class("volumePopup")
  option = class("option")
  help = class("help")
  pad = class("pad")
  shapeSwatch = class("shapeSwatch")
  quiet = class("quiet")
  tool = class("tool")
  chosenTool = class("chosenTool")
  toolbar = class("toolbar")
  sceneBox = class("sceneBox")
  tray = class("tray")
  raised = class("raised")
  fruit = class("fruit")
  dropPad = class("dropPad")
  fieldRow = class("fieldRow")
  warm = class("warm")

let
  panelColor = color(0.12, 0.12, 0.15, 0.8)
  edgeColor = color(0.22, 0.22, 0.28)
  trackColor = color(0.18, 0.18, 0.23)
  accentColor = color(0.30, 0.60, 1.00)
  accentHover = color(0.45, 0.70, 1.00)
  accentPressed = color(0.20, 0.45, 0.85)
  dangerColor = color(0.85, 0.30, 0.30)
  mutedColor = color(0.60, 0.60, 0.68)
  goldColor = color(0.95, 0.75, 0.25)
  leafColor = color(0.30, 0.70, 0.40)
  windowShadow = boxShadow(vec2(0, 8), 24, color(0, 0, 0, 0.5))
  popupShadow = boxShadow(vec2(0, 4), 12, color(0, 0, 0, 0.4))
  noShadow = boxShadow(vec2(0, 0), 0, color(0, 0, 0, 0))
  white = color(1, 1, 1)

let theme = newTheme([
  rule(app, [
    grow 1,
    direction column
  ]),
  rule(page, [
    grow 1,
    direction column,
    gap 16,
    padding 20
  ]),
  rule(header, [
    align Align.finish,
    gap 12
  ]),
  rule(title, [
    font sans,
    fontSize 32
  ]),
  rule(subtitle, [
    font karla,
    fontSize 18,
    textColor mutedColor
  ]),
  rule(group, [
    gap 16
  ]),
  rule(stack, [
    direction column,
    gap 4
  ]),

  rule(card, [
    grow 1,
    direction column,
    gap 10,
    padding 14,
    radius 10,
    background panelColor,
    border 1,
    borderColor edgeColor
  ]),
  rule(card > cardTitle, [
    font sans,
    fontSize 14,
    textColor mutedColor
  ]),
  rule(label, [
    font mono,
    fontSize 12,
    textColor mutedColor,
    width 110
  ]),
  rule(caption, [
    font mono,
    fontSize 12,
    textColor mutedColor
  ]),
  rule(sample, [
    textColor accentColor,
    font sans
  ]),

  rule(swatch, [
    width 80,
    height 56,
    background trackColor,
    justify Justify.center,
    align Align.center,
    fontSize 12
  ]),
  rule(frosted, [
    width 200,
    height 72,
    radius 14,
    border 1,
    borderColor color(1, 1, 1, 0.3),
    background color(0.12, 0.12, 0.16, 0.4),
    justify Justify.center,
    align Align.center
  ]),
  rule(paper, [
    padding 24,
    gap 28,
    radius 8,
    align Align.center,
    background color(0.80, 0.82, 0.86)
  ]),
  rule(secret, [
    padding(8, 12),
    radius 8,
    background trackColor,
    blur 10,
    hover [
      blur 0
    ]
  ]),
  rule(swatch and outline, [
    background color(0, 0, 0, 0),
    border 2,
    borderColor accentColor,
    radius 10
  ]),
  rule(swatch and filled, [
    background dangerColor,
    border 3,
    borderColor white,
    radius 28
  ]),
  rule(swatch and raised, [
    radius 10,
    boxShadow(vec2(0, 2), 6, color(0, 0, 0, 0.5)),
    hover [
      background edgeColor,
      boxShadow(vec2(0, 8), 20, color(0, 0, 0, 0.7))
    ]
  ]),
  rule(nest, [
    padding 8,
    radius 6,
    background trackColor
  ]),
  rule(nest > nest, [
    margin 8,
    background edgeColor
  ]),

  rule(track, [
    height 28,
    gap 4,
    padding(0, 4),
    align Align.center,
    background trackColor,
    radius 6
  ]),
  rule(track > chip, [
    width 20,
    height 20,
    radius 4,
    background accentColor
  ]),
  rule(track > marker, [
    width 18,
    radius 4,
    background dangerColor,
    height 20,
    alignSelf Align.center
  ]),
  rule(bar, [
    height 10,
    radius 3,
    background trackColor
  ]),
  rule(viewport, [
    width 150,
    height 96,
    direction column,
    gap 6,
    padding 6,
    background trackColor,
    radius 6,
    border 1,
    borderColor edgeColor
  ]),
  rule(scrollBoxClass and viewport, [
    width 300,
    height 160,
    padding 6,
    gap 6,
    radius 6,
    background trackColor
  ]),
  rule((viewport > widgetBodyClass) > widgetViewportClass, [
    gap 6
  ]),
  rule(paragraph, [
    font sans,
    fontSize 14,
    textColor mutedColor
  ]),
  rule(linkClass and quiet, [
    textColor mutedColor,
    underline 0,
    hover [
      textColor white,
      underline 1
    ]
  ]),
  rule(quiet > linkClass, [
    textColor white,
    underline 2
  ]),
  rule(narrow, [
    width 180,
    direction column,
    padding 8,
    background trackColor,
    radius 6,
    overflow clip
  ]),
  rule(sliced, [
    width 160,
    height 90,
    padding 14,
    textColor white,
    backgroundImage(panel, slices(7))
  ]),
  rule(tiled, [
    width 160,
    height 90,
    padding 14,
    textColor white,
    backgroundImage(panel, slices(7), fill = Fill.tile)
  ]),
  rule(banner, [
    width 220,
    height 60,
    padding(8, 24),
    align Align.center,
    textColor white,
    backgroundImage(ribbon, slices(4, 20, 4, 20))
  ]),
  rule(item, [
    width 190,
    height 24,
    padding(0, 8),
    align Align.center,
    radius 4,
    background accentColor,
    fontSize 12
  ]),

  rule(canvas, [
    width 640,
    height 360,
    padding 24,
    gap 120,
    align Align.center,
    background trackColor,
    radius 8
  ]),
  rule(node, [
    width 120,
    height 64,
    justify Justify.center,
    align Align.center,
    background panelColor,
    radius 8,
    border 1,
    borderColor edgeColor
  ]),
  rule(wire, [
    stroke accentColor,
    strokeWidth 3,
    hover [
      stroke accentHover,
      strokeWidth 4
    ],
    active [
      stroke dangerColor
    ],
    disabled [
      stroke edgeColor
    ]
  ]),
  rule(guide, [
    stroke mutedColor,
    strokeWidth 1
  ]),
  rule(dotted, [
    stroke mutedColor,
    strokeWidth 4,
    dash(length = 0, spacing = 8, roundness = 1)
  ]),
  rule(dashed, [
    stroke accentColor,
    strokeWidth 3,
    dash(length = 12, spacing = 6, roundness = 0)
  ]),
  rule(pill, [
    stroke dangerColor,
    strokeWidth 6,
    dash(length = 16, spacing = 10, roundness = 0.5)
  ]),

  rule(clipFrame, [
    width 190,
    height 52,
    padding 6,
    radius 6,
    background trackColor,
    border 1,
    borderColor edgeColor,
    overflow clip
  ]),
  rule(modalBackdropClass, [
    background color(0, 0, 0, 0.5)
  ]),
  rule(modalClass > windowBodyClass, [
    padding 12
  ]),
  rule(colorButtonClass, [
    width 32,
    height 24,
    radius 4,
    border 1,
    borderColor edgeColor,
    hover [
      borderColor accentColor
    ]
  ]),
  rule(colorButtonClass > colorSwatchClass, [
    radius 4
  ]),
  rule(colorFieldClass, [
    radius 4
  ]),
  rule(colorHueClass, [
    radius 4
  ]),
  rule(colorAlphaClass, [
    radius 4
  ]),
  rule(colorHandleClass, [
    radius 6,
    border 2,
    borderColor white
  ]),
  rule(colorHueClass > colorHandleClass, [
    width 20,
    height 6,
    alignSelf Align.center,
    radius 3,
    background white,
    border 1,
    borderColor mutedColor
  ]),
  rule(colorAlphaClass > colorHandleClass, [
    width 20,
    height 6,
    alignSelf Align.center,
    radius 3,
    background white,
    border 1,
    borderColor mutedColor
  ]),
  rule(colorChannelBarClass, [
    radius 4
  ]),
  rule(colorChannelBarClass > colorHandleClass, [
    width 6,
    height 20,
    alignSelf Align.center,
    radius 3,
    background white,
    border 1,
    borderColor mutedColor
  ]),
  rule(colorChannelValueClass, [
    font mono,
    fontSize 12,
    textColor mutedColor
  ]),
  rule(popupClass > colorPickerClass, [
    padding 8,
    radius 6,
    background panelColor,
    border 1,
    borderColor edgeColor,
    popupShadow
  ]),
  rule(popupClass and volumePopup, [
    padding 8,
    radius 6,
    background panelColor,
    border 1,
    borderColor edgeColor,
    popupShadow
  ]),
  rule(comboList, [
    width 160,
    direction column,
    padding 4,
    gap 2,
    radius 6,
    background panelColor,
    border 1,
    borderColor edgeColor,
    hover [
      borderColor accentColor
    ]
  ]),
  rule(tooltipClass, [
    direction column,
    padding(4, 8),
    gap 2,
    radius 4,
    background edgeColor,
    popupShadow
  ]),
  rule(tooltipLabelClass, [
    font mono,
    fontSize 13,
    textColor white
  ]),

  rule(buttonClass, [
    padding(10, 18),
    radius 8,
    font sans,
    fontSize 16,
    textColor white
  ]),
  rule(dropdownClass, [
    width 160,
    padding(8, 12),
    gap 8,
    radius 6,
    background panelColor,
    border 1,
    borderColor edgeColor,
    hover [
      borderColor accentColor
    ],
    checked [
      borderColor accentColor
    ],
    disabled [
      background trackColor
    ]
  ]),
  rule(dropdownLabelClass, [
    font sans,
    fontSize 14,
    textColor white
  ]),
  rule(disabled(dropdownClass) > dropdownLabelClass, [
    textColor mutedColor
  ]),
  rule(dropdownListClass, [
    padding 4,
    radius 6,
    background panelColor,
    border 1,
    borderColor edgeColor,
    popupShadow
  ]),
  rule(dropdownListClass > scrollBoxClass, [
    width auto,
    height auto,
    padding 0,
    radius 0,
    background color(0, 0, 0, 0)
  ]),
  rule(dropdownOptionClass, [
    padding(6, 10),
    gap 8,
    radius 4,
    hover [
      background accentColor
    ]
  ]),
  rule(checked(dropdownOptionClass), [
    background trackColor
  ]),
  rule(buttonClass and option, [
    padding(6, 10),
    radius 4,
    fontSize 14,
    hover [
      background accentColor
    ]
  ]),
  rule(buttonClass and help, [
    width 32,
    height 32,
    padding 0,
    justify Justify.center,
    align Align.center,
    radius 16,
    background trackColor,
    hover [
      background accentColor
    ]
  ]),
  rule(buttonClass and primary, [
    width 180,
    height 44,
    background accentColor,
    hover [
      background accentHover
    ],
    active [
      background accentPressed
    ],
    disabled [
      background trackColor,
      textColor mutedColor
    ]
  ]),
  rule(pad, [
    width 220,
    height 80,
    direction column,
    justify Justify.center,
    align Align.center,
    gap 6,
    radius 8,
    background trackColor,
    border 1,
    borderColor edgeColor,
    hover [
      borderColor accentColor
    ],
    active [
      background accentPressed
    ]
  ]),
  rule(shapeSwatch, [
    width 120,
    height 32,
    justify Justify.center,
    align Align.center,
    radius 6,
    background trackColor
  ]),
  rule(tabsClass, [
    grow 1
  ]),
  rule(tabStripClass, [
    gap 2
  ]),
  rule(tabClass, [
    padding(9, 16),
    radius(8, 8, 0, 0),
    gap 8,
    background trackColor,
    hover [
      background edgeColor
    ]
  ]),
  rule(checked(tabClass), [
    background panelColor,
    hover [
      background panelColor
    ]
  ]),
  rule(tabsClass > tabPanelClass, [
    width auto,
    height auto,
    padding 16,
    radius(0, 10, 10, 10),
    background panelColor
  ]),
  rule(tabLabelClass, [
    fontSize 14,
    textColor mutedColor
  ]),
  rule(hover(tabClass) > tabLabelClass, [
    textColor white
  ]),
  rule(checked(tabClass) > tabLabelClass, [
    textColor white
  ]),
  rule(buttonClass and secondary, [
    border 2,
    borderColor edgeColor,
    hover [
      background edgeColor
    ]
  ]),
  rule(buttonClass and tool, [
    padding(6, 12),
    radius 6,
    fontSize 14,
    background trackColor,
    hover [
      background edgeColor
    ],
    active [
      background accentPressed
    ]
  ]),
  rule(buttonClass and tool and chosenTool, [
    background accentColor,
    hover [
      background accentHover
    ]
  ]),
  rule(toolbar, [
    gap 8,
    align Align.center
  ]),
  rule(sceneBox, [
    grow 1,
    minHeight 160,
    radius 6,
    overflow clip
  ]),
  rule(buttonClass and danger, [
    border 2,
    borderColor dangerColor,
    textColor dangerColor,
    hover [
      background dangerColor,
      textColor white
    ],
    disabled [
      borderColor edgeColor,
      textColor mutedColor
    ]
  ]),

  rule(iconButtonClass, [
    padding 6,
    radius 6,
    background trackColor,
    tint mutedColor,
    hover [
      background edgeColor,
      tint white
    ],
    active [
      background accentPressed
    ],
    disabled [
      tint edgeColor
    ]
  ]),
  rule(iconButtonClass and danger, [
    tint dangerColor,
    hover [
      tint white
    ],
    disabled [
      tint edgeColor
    ]
  ]),
  rule(iconButtonClass > widgetIconClass, [
    width 16,
    height 16
  ]),
  rule((iconButtonClass and large) > widgetIconClass, [
    width 32,
    height 32
  ]),

  rule(sliderClass, [
    width 200,
    height 20
  ]),
  rule(sliderClass and widgetVerticalClass, [
    width 20,
    height 140
  ]),
  rule(widgetTrackClass > widgetFillClass, [
    width 4,
    height 4,
    radius 2,
    background accentColor
  ]),
  rule(widgetTrackClass, [
    width 4,
    height 4,
    radius 2,
    background trackColor
  ]),
  rule(sliderClass > widgetKnobClass, [
    width 14,
    height 14,
    radius 7,
    background mutedColor
  ]),
  rule(hover(sliderClass) > widgetKnobClass, [
    background white
  ]),
  rule(active(sliderClass) > widgetKnobClass, [
    background accentHover
  ]),
  rule((sliderClass and large) > widgetKnobClass, [
    width 20,
    height 20,
    radius 10
  ]),
  rule(widgetTrackClass > disabled(widgetFillClass), [
    background edgeColor
  ]),
  rule(disabled(sliderClass) > widgetKnobClass, [
    background edgeColor
  ]),

  rule(progressClass, [
    width 200,
    height 18,
    radius 4,
    background trackColor
  ]),
  rule(progressClass and widgetVerticalClass, [
    width 18,
    height 120
  ]),
  rule(progressClass > widgetFillClass, [
    radius 4,
    background accentColor
  ]),
  rule(progressClass > widgetLabelClass, [
    font mono,
    fontSize 12,
    textColor white
  ]),
  rule(progressClass and large, [
    height 28
  ]),

  rule(checkboxClass, [
    gap 8
  ]),
  rule(checkboxClass > widgetBoxClass, [
    width 18,
    height 18,
    radius 4,
    border 1,
    borderColor edgeColor,
    background trackColor,
    checked [
      borderColor accentColor,
      background accentColor
    ]
  ]),
  rule(hover(checkboxClass) > widgetBoxClass, [
    borderColor mutedColor
  ]),
  rule(checkboxClass > widgetLabelClass, [
    fontSize 14,
    textColor mutedColor,
    checked [
      textColor white
    ]
  ]),
  rule(disabled(checkboxClass) > widgetBoxClass, [
    borderColor edgeColor,
    background panelColor
  ]),
  rule(disabled(checkboxClass) > widgetLabelClass, [
    textColor edgeColor
  ]),

  rule(radioClass, [
    gap 8
  ]),
  rule(radioClass > widgetBoxClass, [
    width 18,
    height 18,
    radius 9,
    border 1,
    borderColor edgeColor,
    background trackColor,
    checked [
      borderColor accentColor
    ]
  ]),
  rule(hover(radioClass) > widgetBoxClass, [
    borderColor mutedColor
  ]),
  rule(widgetDotClass, [
    width 8,
    height 8,
    radius 4,
    background accentColor
  ]),
  rule(menuMarkClass > widgetDotClass, [
    background white
  ]),
  rule(radioClass > widgetLabelClass, [
    fontSize 14,
    textColor mutedColor,
    checked [
      textColor white
    ]
  ]),
  rule(disabled(radioClass) > widgetBoxClass, [
    borderColor edgeColor,
    background panelColor
  ]),
  rule(disabled(radioClass) > widgetLabelClass, [
    textColor edgeColor
  ]),

  rule(scrollbarClass, [
    height 8,
    radius 4,
    background trackColor
  ]),
  rule(scrollbarClass and widgetVerticalClass, [
    width 8,
    height auto
  ]),
  rule(scrollbarClass > widgetThumbClass, [
    radius 4,
    background edgeColor
  ]),
  rule(hover(scrollbarClass) > widgetThumbClass, [
    background mutedColor
  ]),
  rule(active(scrollbarClass) > widgetThumbClass, [
    background accentColor
  ]),
  rule(scrollBoxClass, [
    width 220,
    height 140,
    gap 4,
    radius 6,
    padding 4,
    background trackColor
  ]),
  rule(scrollBoxClass > widgetBodyClass, [
    gap 4
  ]),
  rule(widgetBodyClass > widgetViewportClass, [
    gap 4
  ]),
  rule(scrollBoxClass and sectionScroll, [
    width auto,
    height auto,
    margin(-10, -13, 0, -13),
    padding 0,
    radius 0,
    background color(0, 0, 0, 0)
  ]),
  rule((sectionScroll > widgetBodyClass) > widgetViewportClass, [
    gap 10
  ]),
  rule(sectionScroll > scrollBarRowClass, [
    padding(0, 13)
  ]),
  rule(sectionContent, [
    grow 1,
    direction column,
    gap 10,
    padding(10, 13, 0, 13)
  ]),
  rule(scrollBoxClass and listClass, [
    width 320,
    height 220,
    gap 0
  ]),
  rule(selectableClass, [
    padding(4, 8),
    gap 8,
    radius 4,
    hover [
      background edgeColor
    ]
  ]),
  rule(selected(selectableClass), [
    background accentPressed,
    hover [
      background accentColor
    ]
  ]),
  rule(selectableClass > widgetLabelClass, [
    fontSize 14,
    textColor white
  ]),
  rule(scrollBoxClass and listClass and tray, [
    width 200
  ]),
  rule(dropTarget(listClass), [
    outline 1,
    outlineColor accentColor
  ]),
  rule(dropTarget(dropPad), [
    outline 1,
    outlineColor accentColor
  ]),
  rule(dragged(selectableClass), [
    background edgeColor
  ]),
  rule(dragPreviewClass, [
    padding(4, 8),
    radius 4,
    background edgeColor
  ]),
  rule(dropMarkerClass, [
    radius 1,
    background accentColor
  ]),
  rule(fruit, [
    padding(4, 10),
    radius 4,
    background edgeColor,
    hover [
      background accentPressed
    ]
  ]),

  rule(imageClass and picture, [
    width 96,
    height 96,
    radius 8,
    background trackColor
  ]),

  rule(windowClass, [
    background panelColor,
    radius 8,
    border 1,
    borderColor edgeColor,
    windowShadow,
    front [
      borderColor accentColor
    ]
  ]),
  rule(windowClass > windowTitleClass, [
    padding(4, 6),
    gap 6,
    radius(7, 7, 0, 0),
    background trackColor,
    checked [
      radius 7
    ]
  ]),
  rule(front(windowClass) > windowTitleClass, [
    background edgeColor
  ]),
  rule(windowTitleClass > windowCaptionClass, [
    fontSize 14
  ]),
  rule(collapsingHeaderClass, [
    width 260,
    gap 4
  ]),
  rule(collapsingHeaderClass and foldout, [
    width auto
  ]),
  rule(collapsingBarClass, [
    padding(6, 8),
    gap 8,
    radius 4,
    background trackColor,
    hover [
      background edgeColor
    ]
  ]),
  rule(collapsingBarClass > widgetMarkClass, [
    tint mutedColor
  ]),
  rule(collapsingBarClass > widgetLabelClass, [
    fontSize 14,
    textColor white
  ]),
  rule(collapsingBodyClass, [
    padding(4, 8, 4, 28),
    gap 8
  ]),
  rule((collapsingHeaderClass and foldout) > collapsingBodyClass, [
    padding(4, 0)
  ]),
  rule(menuBarClass, [
    gap 2,
    padding 2,
    background panelColor
  ]),
  rule(menuTitleClass, [
    padding(4, 10),
    radius 4,
    font sans,
    fontSize 14,
    textColor white,
    hover [
      background trackColor
    ],
    focus [
      background accentColor
    ],
    checked [
      background accentColor
    ],
    disabled [
      textColor mutedColor
    ]
  ]),
  rule(menuListClass, [
    minWidth 180,
    padding 4,
    gap 2,
    radius 6,
    background panelColor,
    border 1,
    borderColor edgeColor,
    popupShadow
  ]),
  rule(menuItemClass, [
    padding(5, 8),
    gap 8,
    radius 4,
    hover [
      background accentColor
    ],
    focus [
      background accentColor
    ],
    front [
      background accentColor
    ]
  ]),
  rule(menuItemClass > widgetLabelClass, [
    fontSize 14,
    textColor white
  ]),
  rule(disabled(menuItemClass) > widgetLabelClass, [
    textColor edgeColor
  ]),
  rule(menuListClass > separatorClass, [
    margin(4, 0)
  ]),
  rule(separatorClass, [
    gap 8
  ]),
  rule(separatorClass > widgetLabelClass, [
    fontSize 12,
    textColor mutedColor
  ]),
  rule(menuShortcutClass, [
    fontSize 12,
    textColor mutedColor
  ]),
  rule(menuArrowClass, [
    tint mutedColor
  ]),
  rule(windowButtonClass, [
    width 22,
    height 22,
    radius 4,
    hover [
      background edgeColor
    ]
  ]),
  rule(windowButtonClass > widgetMarkClass, [
    tint mutedColor
  ]),
  rule(hover(windowButtonClass) > widgetMarkClass, [
    tint white
  ]),
  rule(windowClass > windowBodyClass, [
    width auto,
    height auto,
    direction column,
    padding 10,
    gap 8,
    radius 0,
    background color(0, 0, 0, 0)
  ]),
  rule(dockSpaceClass, [
    grow 1,
    minHeight 300
  ]),
  rule(dockFloatClass, [
    padding 4
  ]),
  rule(dockFloatClass > dockSpaceClass, [
    minHeight 0
  ]),
  rule(dockLeafClass > tabPanelClass, [
    padding 0,
    radius(0, 8, 8, 8)
  ]),
  rule(tabPanelClass > windowClass, [
    background color(0, 0, 0, 0),
    radius(0, 8, 8, 8),
    border 1,
    borderColor edgeColor,
    noShadow
  ]),
  rule(dockTabClass, [
    padding(5, 16),
    background trackColor,
    hover [
      background edgeColor
    ]
  ]),
  rule(checked(dockTabClass), [
    background edgeColor,
    hover [
      background edgeColor
    ]
  ]),
  rule(dockSplitterClass, [
    radius 2,
    hover [
      background color(0.30, 0.60, 1.00, 0.60)
    ],
    active [
      background accentColor
    ]
  ]),
  rule(dockSplitterClass and dockAlignedClass, [
    background goldColor
  ]),
  rule(dockGlowClass, [
    background color(0.30, 0.60, 1.00, 0.45),
    active [
      background color(0.30, 0.60, 1.00, 0.70)
    ]
  ]),
  rule(dockMarkerClass, [
    radius 2,
    background accentColor
  ]),
  rule(dockGhostClass, [
    radius 8,
    border 1,
    borderColor accentColor
  ]),
  rule(dockTargetClass, [
    radius 8,
    background color(0.30, 0.60, 1.00, 0.20)
  ]),

  rule(textInputClass, [
    padding(7, 10),
    radius 6,
    background trackColor,
    border 1,
    borderColor edgeColor,
    hover [
      borderColor mutedColor
    ],
    focus [
      borderColor accentColor
    ],
    disabled [
      background panelColor,
      borderColor edgeColor
    ]
  ]),
  rule(textAreaClass, [
    width auto,
    height 140,
    padding(6, 6, 6, 10),
    gap 4,
    radius 6,
    background trackColor,
    border 1,
    borderColor edgeColor,
    hover [
      borderColor mutedColor
    ],
    focus [
      borderColor accentColor
    ],
    disabled [
      background panelColor,
      borderColor edgeColor
    ]
  ]),
  rule(widgetTextClass, [
    font sans,
    fontSize 14,
    textColor white
  ]),
  rule(widgetPlaceholderClass, [
    textColor mutedColor
  ]),
  rule(disabled(widgetTextClass), [
    textColor mutedColor
  ]),
  rule(widgetCaretClass, [
    background accentHover
  ]),
  rule(widgetSelectionClass, [
    background color(0.30, 0.60, 1.00, 0.35)
  ]),

  rule(fieldRow, [
    align Align.center,
    gap 8
  ]),
  rule(fieldRow > numberInputClass, [
    width 1,
    grow 1,
    shrink 1
  ]),
  rule(fieldRow > dragInputClass, [
    width 1,
    grow 1,
    shrink 1
  ]),
  rule(fieldRow > vectorInputClass, [
    grow 1,
    shrink 1
  ]),
  rule(fieldRow > stepperClass, [
    grow 1,
    shrink 1
  ]),
  rule(numberInvalidClass, [
    borderColor dangerColor,
    hover [
      borderColor dangerColor
    ],
    focus [
      borderColor dangerColor
    ]
  ]),
  rule(dragInputClass, [
    padding(7, 10),
    radius 6,
    background trackColor,
    border 1,
    borderColor edgeColor,
    font sans,
    fontSize 14,
    textColor white,
    hover [
      background edgeColor
    ],
    active [
      borderColor accentColor
    ],
    disabled [
      background panelColor,
      textColor mutedColor
    ]
  ]),
  rule(dragInputClass and textInputClass, [
    background trackColor,
    hover [
      background trackColor
    ]
  ]),
  rule(vectorInputClass, [
    gap 4
  ]),
  rule(matrixInputClass, [
    gap 4
  ]),
  rule(matrixRowClass, [
    gap 4
  ]),
  rule(stepperClass, [
    gap 4
  ]),
  rule(stepperButtonClass, [
    width 32,
    radius 6,
    background trackColor,
    border 1,
    borderColor edgeColor,
    font sans,
    fontSize 16,
    textColor white,
    hover [
      background edgeColor
    ],
    active [
      background accentPressed
    ],
    disabled [
      background panelColor,
      textColor edgeColor
    ]
  ]),
  rule(chipInputClass, [
    padding(4, 6),
    radius 6,
    background trackColor,
    border 1,
    borderColor edgeColor,
    hover [
      borderColor mutedColor
    ],
    focus [
      borderColor accentColor
    ],
    disabled [
      background panelColor,
      borderColor edgeColor
    ]
  ]),
  rule(chipListClass, [
    gap 4
  ]),
  rule(chipListClass > textInputClass, [
    padding(3, 4),
    border 0,
    background color(0, 0, 0, 0),
    disabled [
      background color(0, 0, 0, 0)
    ]
  ]),
  rule(chipItemClass, [
    padding(3, 3, 3, 8),
    gap 4,
    radius 4,
    background edgeColor
  ]),
  rule(chipLabelClass, [
    font sans,
    fontSize 13,
    textColor white
  ]),
  rule(disabled(chipLabelClass), [
    textColor mutedColor
  ]),
  rule(chipCloseClass, [
    width 16,
    height 16,
    radius 3,
    hover [
      background mutedColor
    ]
  ]),
  rule(chipCloseClass > widgetMarkClass, [
    tint mutedColor
  ]),
  rule(hover(chipCloseClass) > widgetMarkClass, [
    tint white
  ]),
  rule(fieldRow > fillInputClass, [
    width 1,
    grow 1,
    shrink 1
  ]),
  rule(fillInputClass > widgetLabelClass, [
    font sans,
    fontSize 14,
    textColor white
  ]),
  rule(disabled(fillInputClass) > widgetLabelClass, [
    textColor mutedColor
  ]),
  rule(fillBarClass, [
    background color(0.30, 0.60, 1.00, 0.45)
  ]),
  rule(warm > fillBarClass, [
    background color(1.00, 0.55, 0.20, 0.55)
  ]),
  rule(fillBarClass and fillNegativeClass, [
    background color(0.85, 0.30, 0.30, 0.55)
  ]),
])

type
  LayoutExample = object
    window: WindowState
    boxesOpen: bool
    blur: float32
    shadowBlur: float32
    shadowOffset: float32
    feather: float32
    featherOffset: Vec2
    backdropBlur: float32
    backdropOpacity: float32
    slicesOpen: bool
    justifyOpen: bool
    growOpen: bool

  TextExample = object
    window: WindowState
    fontsOpen: bool
    unicodeOpen: bool
    dynamicOpen: bool
    linksOpen: bool

  TextInputExample = object
    window: WindowState
    inputsOpen: bool
    areasOpen: bool
    selectableOpen: bool
    linksOpen: bool

  InteractionExample = object
    window: WindowState
    mouseOpen: bool
    dragOpen: bool
    menuOpen: bool

  OverlaysExample = object
    window: WindowState
    overlaysOpen: bool
    modalOpen: bool

  Rename = object
    name: string
    title: string
    dialog: WindowState
    opening: bool

  ShelfItems = object
    shelf: int
    names: seq[string]

  ShelfDrop = object
    found: bool
    origin: int
    shelf: int
    index: int
    names: seq[string]

  Shelves = object
    items: array[2, seq[string]]
    selections: array[2, Selection[string]]
    scrolls: array[2, Vec2]
    added: int
    pending: ShelfDrop

  ListsExample = object
    window: WindowState
    outlinerOpen: bool
    playlistOpen: bool
    shelvesOpen: bool
    shelves: Shelves
    longListOpen: bool
    longListScroll: Vec2
    longListSelection: Selection[int]

  LinesExample = object
    window: WindowState
    graphOpen: bool

  ViewportTool = enum
    translateTool, rotateTool, scaleTool, shapesTool, noTool

  OrbitCamera = object
    yaw: float32
    pitch: float32
    distance: float32

  ViewportExample = object
    window: WindowState
    tool: ViewportTool
    space: GizmoSpace
    grid: bool
    occluded: bool
    camera: OrbitCamera
    size: Vec2
    view: Mat4
    projection: Mat4
    cube: Mat4
    dragStart: Mat4
    lastDrag: string
    undo: seq[Mat4]

  NumbersExample = object
    window: WindowState
    fieldsOpen: bool
    vectorsOpen: bool
    dragsOpen: bool
    fillsOpen: bool
    steppersOpen: bool

  Numbers = object
    brightness: float32
    balance: float32
    exposure: float32
    pan: int
    uv: Vec2
    grid: float32
    volume: float32
    progress: int
    warmth: float32
    keywords: seq[string]
    keyword: string
    lockedFill: float32
    count: int
    ratio: float32
    commits: int
    seconds: int
    price: float32
    angle: float32
    position: Vec3
    size: Vec2
    tint: Vec4
    transform: Mat4
    normal: Mat3
    opacity: float32
    frames: int
    offset: Vec2
    pivot: Vec3
    rect: Vec4
    quantity: int
    temperature: float32
    tags: seq[string]
    tag: string
    recipients: seq[string]
    recipient: string
    lockedCount: int
    lockedOpacity: float32
    lockedTags: seq[string]
    lockedTag: string
    locked: bool

  WidgetsExample = object
    window: WindowState
    buttonsOpen: bool
    slidersOpen: bool
    togglesOpen: bool
    colorsOpen: bool
    headersOpen: bool
    imagesOpen: bool
    disabledOpen: bool

  Choice = object
    selected: int
    list: DropdownState

  Interaction = object
    downs: array[MouseButton, int]
    ups: array[MouseButton, int]
    clicks: array[MouseButton, int]
    passedClicks: int
    blockedClicks: int
    blocked: bool
    carrying: bool
    drops: int
    droppedFiles: seq[string]
    droppedUrl: string
    droppedText: string
    scrolled: float32
    menu: MenuState
    pinned: bool
    choice: string

  Menus = object
    state: MenuState
    resetLayout: bool
    quit: bool

  Quality = enum
    draft = "Draft"
    standard = "Standard"
    best = "Best"

  Widgets = object
    atlas: Atlas
    count: int
    playing: bool
    loaded: bool
    coverClicks: int
    volume: float32
    volumeChanges: int
    gain: float32
    steps: float32
    levels: array[3, float32]
    muted: bool
    looping: bool
    toggles: int
    seek: float32
    quality: Quality
    qualityList: DropdownState
    qualityChanges: int
    accent: Color
    accentPicker: ColorPickerState
    tint: Color
    tintPicker: ColorPickerState
    renderOpen: bool
    audioOpen: bool
    headerToggles: int

  TextInputs = object
    name: string
    city: string
    command: string
    history: seq[string]
    sentence: string
    scripts: string
    notes: string
    notesOffset: Vec2
    log: string
    logOffset: Vec2
    lockedOffset: Vec2
    code: string
    codeOffset: Vec2
    changes: int
    locked: bool

  Selections = object
    nodes: Selection[string]
    nodesScroll: Vec2
    locked: seq[bool]
    opened: string
    tracks: Selection[int]
    tracksScroll: Vec2
    playing: int

  Links = object
    opened: string
    copied: string
    menu: MenuState
    menuLink: string
    website: string
    message: string
    messageOffset: Vec2

  DynamicText = object
    frame: int
    last: MonoTime
    frameTime: float

  Docking = object
    layout: DockLayout

  State = object
    clicks: int
    wireClicks: int
    lastWire: string
    volume: float32
    volumeOpen: bool
    resets: int
    top: Choice
    locked: bool
    lockedChoice: Choice
    menus: Menus
    interaction: Interaction
    widgets: Widgets
    textInputs: TextInputs
    docking: Docking
    dynamicText: DynamicText
    links: Links
    selections: Selections
    layout: LayoutExample
    widgetsExample: WidgetsExample
    textExample: TextExample
    textInputExample: TextInputExample
    interactionExample: InteractionExample
    overlaysExample: OverlaysExample
    listsExample: ListsExample
    linesExample: LinesExample
    viewportExample: ViewportExample
    numbers: Numbers
    numbersExample: NumbersExample
    rename: Rename
    overflowChoice: Overflow
    overflowOffset: Vec2

const fruits = ["Apple", "Banana", "Cherry", "Grape", "Pear"]


var sectionOffsets: Table[Id, Vec2]


let sectionOverflow = [
  horizontalOverflow scroll,
  verticalOverflow clip
]

let fitOverflow = [
  horizontalOverflow fit,
  verticalOverflow clip
]


template section(ui: var Ui; name: string; overflow: openArray[Property]; body: untyped) =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let frame = ui.boxAt(id, "", [card], [])
  ui.text(name, [cardTitle])

  ui.scrollBox(sectionOffsets.mgetOrPut(frame.id, vec2(0, 0)), [sectionScroll], overflow):
    ui.box([sectionContent]):
      body

  ui.closeBox(frame)


template section(ui: var Ui; name: string; body: untyped) =
  ui.section(name, sectionOverflow):
    body


proc fonts(ui: var Ui) =
  ui.section("Fonts"):
    ui.text("Roboto Medium, baked at 12, 14, 16 and 32", [
      font sans,
      fontSize 16
    ])
    ui.text("JetBrains Mono Regular, monospace", [
      font mono,
      fontSize 16
    ])
    ui.text("Karla Regular, baked at 18 and 24", [
      font karla,
      fontSize 24
    ])
    ui.text("ProggyClean, pixel font at 13", [
      font proggy,
      fontSize 13
    ])
    ui.box([group], [
      gap 12,
      align Align.finish
    ]):
      for size in [12'f32, 20, 32, 48]:
        ui.text($size.int, [sample], [fontSize size])

      ui.text("20 and 48 scaled from 32", [caption])


const
  boxesWidth = 457'f32
  alignGap = 10'f32


proc boxes(ui: var Ui) =
  ui.section("Boxes"):
    ui.box([group], [gap 12]):
      ui.box("square", [swatch]): discard
      ui.box("radius", [swatch], [radius 14]): discard
      ui.box("corners", [swatch], [radius(0, 20, 0, 20)]): discard
      ui.box("border", [swatch, outline]): discard
      ui.box("both", [swatch, filled]): discard

    ui.box([group], [gap 12]):
      ui.box("dashed", [swatch, outline], [borderDash(8, 6, 0)]): discard
      ui.box("dotted", [swatch, outline], [borderDash(0, 6)]): discard
      ui.box("square", [swatch, outline], [
        radius 0,
        borderDash(8, 6, 0)
      ]): discard
      ui.box("thick", [swatch, filled], [
        border 4,
        borderDash(10, 10, 0.5)
      ]): discard
      ui.box("hover me", [swatch, outline], [
        borderDash(8, 6, 0),
        hover [
          borderDash(0, 0)
        ]
      ]): discard

    ui.box([group], [gap 12]):
      ui.box("4 colors", [swatch], [gradient(dangerColor, goldColor, accentColor, leafColor)]): discard
      ui.box("opposite", [swatch], [gradient(accentColor, dangerColor, accentColor, dangerColor)]): discard
      ui.box("fade", [swatch], [
        gradient(accentColor, accentColor, color(0.30, 0.60, 1.00, 0), accentColor)
      ]): discard
      ui.box("rounded", [swatch], [
        radius 14,
        gradient(goldColor, dangerColor, accentPressed, dangerColor)
      ]): discard

    ui.box([group], [gap 12]):
      ui.box([nest], [padding 12]):
        ui.box([nest]):
          ui.text("padding 12, margin 8, padding 8", [caption], [textColor white])

      ui.box([track], [
        width 220,
        height 42,
        padding 6,
        gap 8
      ]):
        ui.box("shrink 1", [swatch], [
          width 150,
          height 30,
          shrink 1,
          background accentColor,
          radius 6
        ]): discard
        ui.box("shrink 1", [swatch], [
          width 150,
          height 30,
          shrink 1,
          background accentColor,
          radius 6
        ]): discard


proc boxShadows(ui: var Ui) =
  ui.section("Box shadows"):
    ui.box([group], [
      gap 24,
      padding(8, 12, 20, 12)
    ]):
      ui.box("hover me", [swatch, raised]): discard
      ui.box("blur 0", [swatch], [
        radius(0, 20, 0, 20),
        boxShadow(vec2(6, 6), 0, accentPressed)
      ]): discard
      ui.box("corners", [swatch], [
        radius(0, 20, 0, 20),
        boxShadow(vec2(0, 6), 12, dangerColor)
      ]): discard
      ui.box("glow", [swatch, outline], [
        boxShadow(vec2(0, 0), 16, accentColor)
      ]): discard
      ui.box("inner", [swatch], [
        radius 10,
        innerBoxShadow(vec2(0, 4), 10, color(0, 0, 0, 0.8))
      ]): discard
      ui.box("inner glow", [swatch, outline], [
        innerBoxShadow(vec2(0, 0), 16, accentColor)
      ]): discard


proc behindGlass(ui: var Ui) =
  ui.box([group], [gap 12]):
    ui.box("red", [swatch], [background dangerColor]): discard
    ui.box("blue", [swatch], [background accentColor]): discard
    ui.box("white", [swatch], [
      background white,
      textColor panelColor
    ]): discard
    ui.box("outline", [swatch, outline]): discard


proc frostedGlass(ui: var Ui; state: var LayoutExample) =
  ui.section("Backdrop blur"):
    ui.box([stack], [gap 12]):
      ui.behindGlass()

      ui.layer([frosted], [
        margin(-52, 0, 0, 60),
        opacity state.backdropOpacity,
        backdropBlur state.backdropBlur
      ]):
        ui.text("frosted")

      ui.box([group], [
        gap 12,
        align Align.center
      ]):
        ui.text("blur", [label])
        ui.slider(state.backdropBlur, 0, 64)

      ui.box([group], [
        gap 12,
        align Align.center
      ]):
        ui.text("opacity", [label])
        ui.slider(state.backdropOpacity, 0, 1)


proc blurredLayers(ui: var Ui; state: var LayoutExample) =
  ui.section("Blur"):
    ui.box([stack], [
      gap 12,
      padding(0, 0, 16, 0)
    ]):
      ui.layer([group], [
        padding 8,
        blur state.blur
      ]):
        ui.behindGlass()

      ui.box([group], [
        gap 12,
        align Align.center
      ]):
        ui.text("blur", [label])
        ui.slider(state.blur, 0, 64)

      ui.box([group], [
        gap 12,
        align Align.center
      ]):
        ui.text("hover to reveal", [label])
        ui.layer([secret]):
          ui.text("The cake is a lie")


proc shapes(ui: var Ui; shaded, glow: Property) =
  ui.layer([], [shaded]):
    ui.image(ring, [], [
      width 64,
      height 64,
      tint dangerColor
    ])

  ui.layer([], [shaded]):
    ui.text("Text", [], [
      fontSize 40,
      textColor white
    ])

  ui.layer([], [shaded]):
    ui.text("🎉", [], [fontSize 48])

  ui.layer([group], [shaded]):
    ui.box([swatch], [
      width 40,
      background accentColor
    ]): discard
    ui.box([swatch], [
      width 40,
      radius 20,
      background accentColor
    ]): discard

  ui.layer([], [glow]):
    ui.image(plusIcon, [], [
      width 48,
      height 48
    ])


proc engraved(ui: var Ui) =
  ui.layer([], [
    innerContentShadow(vec2(0, 2), 3, color(0, 0, 0, 0.7)),
    contentShadow(vec2(0, 1), 0, color(1, 1, 1, 0.6))
  ]):
    ui.text("Engraved", [], [
      fontSize 72,
      textColor accentColor
    ])


proc featheredBoxes(ui: var Ui; amount: float32) =
  ui.box([group], [
    gap 24,
    padding(8, 12, 8, 12)
  ]):
    ui.box("all", [swatch], [
      background accentColor,
      feather amount
    ]): discard
    ui.box("sides", [swatch], [
      background accentColor,
      feather(0, amount)
    ]): discard
    ui.box("bottom", [swatch], [
      background accentColor,
      radius 14,
      feather(0, 0, amount, 0)
    ]): discard
    ui.box("gradient", [swatch], [
      radius 20,
      gradient(dangerColor, goldColor, accentColor, leafColor),
      feather amount
    ]): discard
    ui.box("shadow", [swatch], [
      radius 14,
      background goldColor,
      textColor panelColor,
      boxShadow(vec2(0, 0), 16, dangerColor),
      feather amount
    ]): discard


const
  fadingRows = 16
  fadingRowHeight = 24'f32
  fadingView = 140'f32


proc fadingList(ui: var Ui; offset: var Vec2; amount: float32) =
  let hidden = fadingRows * fadingRowHeight - fadingView
  let above = min(amount, offset.y)
  let below = min(amount, hidden - offset.y)

  ui.layer([], [contentFeather(above, 0, below, 0)]):
    ui.scrollBox(offset, [], [
      width 160,
      height fadingView
    ]):
      ui.box([stack], [
        gap 0,
        grow 1
      ]):
        for row in 1 .. fadingRows:
          ui.box("Row " & $row, [], [height fadingRowHeight]): discard


proc featheredGlass(ui: var Ui; amount: float32) =
  ui.box([stack], [gap 12]):
    ui.behindGlass()

    ui.layer([frosted], [
      margin(-60, 0, 0, 60),
      border 0,
      backdropBlur 12,
      contentFeather amount
    ]):
      ui.text("soft glass")


proc featheredEdges(ui: var Ui; state: var LayoutExample) =
  ui.section("Feathered edges"):
    ui.box([stack], [gap 12]):
      ui.featheredBoxes(state.feather)

      ui.box([group], [gap 24]):
        ui.fadingList(state.featherOffset, state.feather)
        ui.featheredGlass(state.feather)

      ui.box([group], [
        gap 12,
        align Align.center
      ]):
        ui.text("feather", [label])
        ui.slider(state.feather, 0, 40)


proc contentShadows(ui: var Ui; state: var LayoutExample) =
  ui.section("Content shadows"):
    let offset = vec2(state.shadowOffset, state.shadowOffset)

    ui.box([stack], [gap 12]):
      ui.box([paper]):
        ui.shapes(
          contentShadow(offset, state.shadowBlur, color(0, 0, 0, 0.6)),
          contentShadow(vec2(0, 0), state.shadowBlur, accentPressed)
        )

      ui.box([paper]):
        ui.shapes(
          innerContentShadow(offset, state.shadowBlur, color(0, 0, 0, 0.6)),
          innerContentShadow(vec2(0, 0), state.shadowBlur, accentPressed)
        )

      ui.box([paper]):
        ui.engraved()

      ui.box([group], [
        gap 12,
        align Align.center
      ]):
        ui.text("blur", [label])
        ui.slider(state.shadowBlur, 0, 32)

      ui.box([group], [
        gap 12,
        align Align.center
      ]):
        ui.text("offset", [label])
        ui.slider(state.shadowOffset, -20, 20)


proc justifyDemo(ui: var Ui) =
  ui.section("Justify"):
    for value in Justify:
      ui.box([group], [
        gap 8,
        align Align.center
      ]):
        ui.text($value, [label])
        ui.box([track], [
          grow 1,
          justify value
        ]):
          for _ in 0 ..< 3:
            ui.box([chip]): discard


proc alignDemo(ui: var Ui) =
  ui.section("Align"):
    ui.box([group], [gap alignGap]):
      for value in [Align.start, Align.center, Align.finish, Align.stretch]:
        ui.box([stack], [
          grow 1,
          minWidth (boxesWidth - 3 * alignGap) / 4
        ]):
          ui.text($value, [label], [width auto])
          ui.box([track], [
            height 80,
            gap 6,
            padding 6,
            justify Justify.center,
            align value
          ]):
            for height in [20'f32, 44, 30]:
              ui.box([chip], [
                width 18,
                height(if value != Align.stretch: height.pixels else: auto)
              ]): discard

            ui.box([marker]): discard


proc justifyAndAlign(ui: var Ui) =
  ui.box([stack], [
    grow 1,
    gap 16
  ]):
    ui.justifyDemo()
    ui.alignDemo()


proc growDemo(ui: var Ui) =
  ui.section("Grow and gap"):
    ui.box([group], [
      gap 6,
      height 32
    ]):
      ui.box("fixed 70", [swatch], [
        width 70,
        height auto,
        background edgeColor,
        radius 6
      ]): discard
      ui.box("grow 1", [swatch], [
        width auto,
        height auto,
        grow 1,
        radius 6
      ]): discard
      ui.box("grow 2", [swatch], [
        width auto,
        height auto,
        grow 2,
        background accentColor,
        radius 6
      ]): discard

    ui.box([stack]):
      for inset in [0'f32, 40, 80]:
        ui.box([bar], [margin(0, inset)]): discard


proc percentDemo(ui: var Ui) =
  ui.section("Percentages"):
    ui.box([group], [
      gap 6,
      height 32
    ]):
      for share in [50'f32, 30, 20]:
        ui.box($share.int & "%", [swatch], [
          width share.percent,
          height 100.percent,
          radius 6
        ]): discard

    ui.box("50%, at least 120, at most 160", [swatch], [
      width 50.percent,
      minWidth 120,
      maxWidth 160,
      height 32,
      background accentColor,
      radius 6
    ]): discard

    ui.box([track], [
      height 60,
      gap 6,
      padding 6,
      align Align.finish
    ]):
      for share in [25'f32, 50, 75, 100]:
        ui.box([chip], [
          width 25.percent,
          height share.percent
        ]): discard


proc ratioDemo(ui: var Ui) =
  ui.section("Aspect ratio"):
    ui.box([group], [gap 6]):
      for _ in 0 ..< 6:
        ui.box("1:1", [swatch], [
          width auto,
          height auto,
          grow 1,
          aspectRatio 1,
          radius 6
        ]): discard

    ui.box("50% wide, 16:9", [swatch], [
      width 50.percent,
      height auto,
      aspectRatio 16 / 9,
      background accentColor,
      radius 6
    ]): discard


proc anchoredSpots(ui: var Ui) =
  for across in [0'f32, 50, 100]:
    for down in [0'f32, 50, 100]:
      ui.keyed((across, down)):
        ui.box($across.int & "%, " & $down.int & "%", [caption], [
          anchored(vec2(across.percent, down.percent)),
          margin 8
        ]): discard


proc anchoredCorner(ui: var Ui; name: string; fraction: Vec2) =
  ui.box(name, [swatch], [radius 10]):
    ui.box("3", [caption], [
      anchored(fraction, pivot = vec2(0.5, 0.5)),
      padding(2, 7),
      radius 9,
      background dangerColor,
      textColor white
    ]): discard


proc anchoredDemo(ui: var Ui) =
  ui.section("Anchored boxes"):
    ui.box([track], [height 110]):
      ui.anchoredSpots()

    ui.box([group], [
      gap 24,
      padding(10, 12)
    ]):
      ui.anchoredCorner("top right", vec2(1, 0))
      ui.anchoredCorner("bottom", vec2(0.5, 1))
      ui.anchoredCorner("left", vec2(0, 0.5))


proc overflowRadios(ui: var Ui; state: var State) =
  ui.box([stack], [gap 6]):
    ui.radioGroup("overflow"):
      for value in Overflow:
        ui.keyed(value):
          ui.radio(state.overflowChoice, value, $value)


proc overflowBox(ui: var Ui; state: var State) =
  ui.box([stack]):
    ui.text($state.overflowChoice, [label])

    ui.scrollBox(state.overflowOffset, [viewport], [overflow state.overflowChoice]):
      for index in 1 .. 6:
        ui.box("item " & $index, [item], [width 400]): discard


proc overflowDemo(ui: var Ui; state: var State) =
  ui.section("Overflow"):
    ui.box([group], [
      gap 12,
      minWidth boxesWidth,
      justify spaceBetween
    ]):
      ui.overflowRadios(state)
      ui.overflowBox(state)


proc growAndOverflow(ui: var Ui; state: var State) =
  ui.box([stack], [
    grow 1,
    gap 16
  ]):
    ui.growDemo()
    ui.percentDemo()
    ui.ratioDemo()
    ui.anchoredDemo()
    ui.overflowDemo(state)


const lorem =
  "Impressive wraps text at word boundaries, breaks words longer than the line, and clamps to a number of" &
  " lines with an ellipsis."


proc alignedText(ui: var Ui; alignment: TextAlign) =
  ui.keyed(alignment):
    ui.box([stack]):
      ui.text("textAlign " & $alignment, [label])

      ui.box([narrow]):
        ui.text("Every wrapped line is aligned on its own", [paragraph], [
          wrap true,
          selectable true,
          textAlign alignment
        ])

      ui.box([narrow]):
        ui.text("One line", [paragraph], [
          selectable true,
          textAlign alignment
        ])

      ui.box([narrow]):
        ui.text("With maxLines 2, the line cut by the ellipsis is aligned too, as you can see here", [paragraph], [
          wrap true,
          maxLines 2,
          selectable true,
          textAlign alignment
        ])


proc textAlignDemo(ui: var Ui) =
  ui.box([group], [
    gap 12,
    align Align.start
  ]):
    for alignment in [TextAlign.left, TextAlign.center, TextAlign.right]:
      ui.alignedText(alignment)


proc spacedText(ui: var Ui; name: string; spacing: Property) =
  ui.keyed(name):
    ui.box([stack]):
      ui.text(name, [label])

      ui.box([narrow]):
        ui.text("Extra space goes evenly above and below each line 🎬", [paragraph], [
          wrap true,
          selectable true,
          spacing
        ])


proc lineHeightDemo(ui: var Ui) =
  ui.box([group], [
    gap 12,
    align Align.start
  ]):
    ui.spacedText("lineHeight 100%", lineHeight 100.percent)
    ui.spacedText("lineHeight 150%", lineHeight 150.percent)
    ui.spacedText("lineHeight 30", lineHeight 30)


proc textDemo(ui: var Ui) =
  ui.section("Text"):
    ui.box([stack], [gap 12]):
      ui.box([group], [
        gap 12,
        align Align.start
      ]):
        ui.box([stack]):
          ui.text("wrap", [label])
          ui.box([narrow]):
            ui.text(lorem, [paragraph], [wrap true])

        ui.box([stack]):
          ui.text("maxLines 2", [label])
          ui.box([narrow]):
            ui.text(lorem, [paragraph], [
              wrap true,
              maxLines 2
            ])

      ui.box([group], [
        gap 12,
        align Align.start
      ]):
        ui.box([stack]):
          ui.text("single line", [label])
          ui.box([narrow]):
            ui.text(lorem, [paragraph])

        ui.box([stack]):
          ui.text("long word", [label])
          ui.box([narrow]):
            ui.text("Supercalifragilisticexpialidocious_and_then_some_more", [paragraph], [wrap true])

      ui.box([stack]):
        ui.text("shrinking row", [label])
        ui.box([group], [
          width 260,
          gap 8,
          align Align.start
        ]):
          ui.box([chip], [
            width 20,
            height 20,
            radius 4,
            background accentColor
          ]): discard
          ui.text(lorem, [paragraph], [
            wrap true,
            shrink 1
          ])

      ui.textAlignDemo()
      ui.lineHeightDemo()


proc sliceDemo(ui: var Ui) =
  ui.section("9-slices"):
    ui.box([stack], [gap 12]):
      ui.box([group], [
        gap 12,
        align Align.start
      ]):
        ui.box([stack]):
          ui.text("stretch", [label])
          ui.box("stretched", [sliced]): discard

        ui.box([stack]):
          ui.text("tile", [label])
          ui.box("tiled", [tiled]): discard

      ui.box([group], [
        gap 12,
        align Align.start
      ]):
        ui.box([stack]):
          ui.text("tint", [label])
          ui.box("tinted", [sliced], [backgroundImage(panel, slices(7), tint = dangerColor)]): discard

        ui.box([stack]):
          ui.text("radius", [label])
          ui.box("rounded", [sliced], [radius 16]): discard

      ui.box([group], [
        gap 12,
        align Align.start
      ]):
        ui.box([stack]):
          ui.text("smaller than slices", [label], [width 150])
          ui.box([sliced], [
            width 10,
            height 10,
            padding 0
          ]): discard

        ui.box([stack]):
          ui.text("slices(4, 20, 4, 20)", [label], [width 150])
          ui.box("asymmetric", [banner]): discard


proc buttons(ui: var Ui; state: var State) =
  ui.section("Buttons"):
    ui.box([group], [
      gap 12,
      align Align.center
    ]):
      if ui.button("Clicked " & $state.clicks & " times", [primary]).clicked:
        inc state.clicks

      if ui.button("Reset", [danger]).clicked:
        state.clicks = 0
        inc state.resets

      ui.text("resets: " & $state.resets, [caption])


proc connect(ui: var Ui; source, target: Handle; class: Class): Handle {.discardable.} =
  ui.line([
    knot(right(source), after = right(source, vec2(60, 0))),
    knot(left(target), before = left(target, vec2(-60, 0)))
  ], [class])


proc clickedWire(state: var State; wire: Handle; name: string) =
  if wire.clicked:
    inc state.wireClicks
    state.lastWire = name


proc nodeGraph(ui: var Ui; state: var State) =
  ui.section("Node graph"):
    ui.box([canvas], [
      justify Justify.spaceBetween,
      gap 0
    ]):
      var texture, noise, mix, blur, output: Handle

      ui.box([stack], [gap 48]):
        texture = ui.box("Texture", [node]): discard
        noise = ui.box("Noise", [node]): discard

      ui.box([stack], [gap 48]):
        mix = ui.box("Mix", [node]): discard
        blur = ui.box("Blur", [node]): discard

      output = ui.box("Output", [node]): discard

      state.clickedWire(ui.connect(texture, mix, wire), "Texture to Mix")
      state.clickedWire(ui.connect(noise, mix, wire), "Noise to Mix")
      state.clickedWire(ui.connect(mix, output, wire), "Mix to Output")
      ui.connect(noise, blur, dashed)
      ui.connect(blur, output, pill)

      ui.line([
        knot(bottom(output), after = bottom(output, vec2(0, 120))),
        knot(bottom(noise), before = bottom(noise, vec2(0, 120)))
      ], [dotted])

    ui.text("wires clicked " & $state.wireClicks & " times, last " & state.lastWire, [caption])


proc fruitPicker(ui: var Ui; choice: var Choice) =
  ui.dropdown(choice.selected, choice.list, fruits[choice.selected]):
    for index, fruit in fruits:
      ui.option(index, fruit)


proc impressiveMenu(ui: var Ui; menus: var Menus) =
  ui.menu("Impressive"):
    menus.resetLayout = ui.menuItem("Reset Layout").clicked
    ui.separator()
    menus.quit = ui.menuItem("Quit").clicked


proc examplesMenu(ui: var Ui; layout: var LayoutExample; widgets: var WidgetsExample; text: var TextExample;
    textInput: var TextInputExample; interaction: var InteractionExample; overlays: var OverlaysExample;
    lists: var ListsExample; lines: var LinesExample; numbers: var NumbersExample;
    viewport: var ViewportExample) =
  ui.menu("Examples"):
    ui.menuItem(layout.window.open, "Layout")
    ui.menuItem(widgets.window.open, "Widgets")
    ui.menuItem(text.window.open, "Text")
    ui.menuItem(textInput.window.open, "Text input")
    ui.menuItem(numbers.window.open, "Numbers and chips")
    ui.menuItem(interaction.window.open, "Interaction")
    ui.menuItem(overlays.window.open, "Overlays")
    ui.menuItem(lists.window.open, "Lists")
    ui.menuItem(lines.window.open, "Lines")
    ui.menuItem(viewport.window.open, "Viewport")


proc menuDemo(ui: var Ui; state: var State) =
  ui.menuBar(state.menus.state):
    ui.impressiveMenu(state.menus)
    ui.examplesMenu(state.layout, state.widgetsExample, state.textExample, state.textInputExample,
      state.interactionExample, state.overlaysExample, state.listsExample, state.linesExample, state.numbersExample,
      state.viewportExample)


proc overlayDemo(ui: var Ui; state: var State) =
  ui.section("Overlays"):
    ui.box([group], [align Align.center]):
      ui.box([clipFrame]):
        ui.fruitPicker(state.top)

      ui.text("inside overflow clip", [caption])
      let helpButton = ui.button("?", [help])

      ui.tooltip(helpButton, rightOf(helpButton, vec2(8, 0))):
        ui.text("overlays draw above everything", [caption], [textColor white])
        ui.text("tooltips are overlays shown after a hover delay", [caption])

    ui.box([stack]):
      ui.box([group], [align Align.center]):
        if ui.button("Clicked " & $state.clicks & " times", [primary]).clicked:
          inc state.clicks

        let volume = ui.button("Volume " & $int(state.volume * 100) & "%", [primary])

        if volume.clicked:
          state.volumeOpen = not state.volumeOpen

        ui.popup(state.volumeOpen, below(volume, vec2(0, 4)), [volumePopup]):
          ui.slider(state.volume, 0, 1, orientation = vertical, style = [height 120])

      ui.text("popups stay open until a press outside or Escape", [caption])


proc renameModal(ui: var Ui; rename: var Rename) =
  ui.section("Modal"):
    ui.box([group], [
      gap 12,
      align Align.center
    ]):
      if ui.button("Rename", [primary]).clicked:
        rename.title = rename.name
        rename.dialog.open = true
        rename.opening = true

      ui.text("name: " & rename.name, [caption])


proc renameDialog(ui: var Ui; rename: var Rename) =
  rename.dialog.size = vec2(400, 160)

  ui.window(rename.dialog, "Rename", [
    modal true,
    overflow clip
  ]):
    if rename.opening:
      ui.focusNext()
      rename.opening = false

    ui.textInput(rename.title, "Title")
    ui.text("Tab stays inside the dialog, Escape closes it and focus goes back", [caption])

    ui.box([], [
      gap 8,
      justify Justify.finish
    ]):
      if ui.button("Cancel", [secondary]).clicked:
        rename.dialog.open = false

      if ui.button("Rename", [primary]).clicked:
        rename.name = rename.title
        rename.dialog.open = false


proc disabledWidgets(ui: var Ui; state: var State) =
  ui.section("Disabled"):
    ui.checkbox(state.locked, "Disable")

    ui.box([group], [
      gap 12,
      align Align.center,
      disabled state.locked
    ]):
      if ui.button("Clicked " & $state.clicks & " times", [primary]).clicked:
        inc state.clicks

      ui.checkbox(state.widgets.muted, "Muted")

      ui.keyed("locked"):
        ui.fruitPicker(state.lockedChoice)


proc specimen(ui: var Ui; name, text: string; style: openArray[Property] = []) =
  ui.box([group], [
    gap 12,
    align Align.center
  ]):
    ui.text(name, [label])
    ui.text(text, [sample], style)


proc scripts(ui: var Ui) =
  ui.section("Scripts"):
    ui.specimen("Latin", "Café, naïve, Œuvre, Straße")
    ui.specimen("Greek", "Καλημέρα κόσμε")
    ui.specimen("Cyrillic", "Привет, мир")
    ui.specimen("Japanese", "日本語のファイル名.mp4", [language "ja"])
    ui.specimen("Chinese", "中文标题：你好，世界", [language "zh"])
    ui.specimen("Korean", "한국어 제목입니다", [language "ko"])
    ui.specimen("Missing", "\uE000 \uE001 draw as tofu")


proc hanForms(ui: var Ui) =
  ui.section("Han forms by language"):
    ui.box([group], [gap 24]):
      for (name, code) in [("Japanese", "ja"), ("Chinese", "zh"), ("Korean", "ko")]:
        ui.keyed(code):
          ui.box([stack]):
            ui.text(name, [label])
            ui.text("直 骨 角 写", [sample], [
              fontSize 32,
              language code
            ])


proc emoji(ui: var Ui) =
  ui.section("Emoji"):
    ui.specimen("Faces", "😀 😂 🥹 😎 🤔 😴")
    ui.specimen("Hearts", "❤️ 🧡 💛 💚 💙 💜")
    ui.specimen("Skin tones", "👋 👋🏻 👋🏼 👋🏽 👋🏾 👋🏿")
    ui.specimen("Sequences", "❤️‍🔥 🏴‍☠️ 🐕‍🦺 😶‍🌫️ 🧑‍🎨")
    ui.specimen("Flags", "🇦🇷 🇮🇹 🇺🇾 🇮🇪 🇯🇵")
    ui.specimen("Keycaps", "1️⃣ 2️⃣ 3️⃣ #️⃣ *️⃣")
    ui.specimen("Large", "🎬 🎧 🚀", [fontSize 32])


proc mixedText(ui: var Ui) =
  ui.section("Mixed and wrapped"):
    ui.box([group], [
      gap 12,
      align Align.start
    ]):
      ui.box([narrow], [width 240]):
        ui.text("Now playing 🎬 君の名は。 — Sparkle ✨ by RADWIMPS 🇯🇵, added by 👩‍💻 Ana", [paragraph], [
          wrap true,
          language "ja"
        ])

      ui.box([narrow], [width 240]):
        ui.text("春眠不覚暁 処処聞啼鳥 夜来風雨声 花落知多少 🌸 床前明月光 疑是地上霜 挙頭望山月 低頭思故郷 🌙", [paragraph], [
          wrap true,
          maxLines 3,
          language "zh"
        ])


proc buttonsWhere(handle: Handle; check: proc (handle: Handle; button: MouseButton): bool {.nimcall.}): string =
  for button in MouseButton:
    if check(handle, button):
      result.add $button & " "


proc counts(values: array[MouseButton, int]): string =
  for button, value in values:
    if result.len > 0:
      result.add ", "

    result.add $button & " " & $value


proc count(interaction: var Interaction; handle: Handle) =
  for button in MouseButton:
    if handle.mouseDown(button):
      inc interaction.downs[button]

    if handle.mouseUp(button):
      inc interaction.ups[button]

    if handle.clicked(button):
      inc interaction.clicks[button]


proc mouseButtonsDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Mouse buttons"):
    let target = ui.box([pad]):
      ui.text("press, hold and drag out", [caption])
      ui.text("with any mouse button", [caption])

    interaction.count(target)
    ui.text("hovered  " & $target.hovered, [caption])
    ui.text("pressed  " & target.buttonsWhere(pressed), [caption])
    ui.text("held     " & target.buttonsWhere(held), [caption])
    ui.text("down     " & counts(interaction.downs), [caption])
    ui.text("up       " & counts(interaction.ups), [caption])
    ui.text("clicked  " & counts(interaction.clicks), [caption])


proc clickThroughDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Click-through"):
    ui.box([group]):
      let passing = ui.box([pad]):
        ui.text("text passes clicks", [caption])

      if passing.clicked:
        inc interaction.passedClicks

      let blocking = ui.box([pad]):
        ui.text("this text blocks clicks", [caption], [clickThrough false])

      if blocking.clicked:
        inc interaction.blockedClicks

    ui.text("box clicks " & $interaction.passedClicks & " and " & $interaction.blockedClicks, [caption])


proc cursorSwatch(ui: var Ui; shape: MouseCursor) =
  ui.keyed(shape):
    ui.box([shapeSwatch], [cursor shape]):
      ui.text(($shape).replace("Cursor", ""), [caption])


proc cursorsDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Cursors"):
    for shapes in [arrowCursor .. diagonalCursor, antiDiagonalCursor .. crosshairCursor, moveCursor .. hiddenCursor]:
      ui.keyed(shapes.a):
        ui.box([group]):
          for shape in shapes:
            ui.cursorSwatch(shape)

    ui.box([group], [align Align.center]):
      ui.box([pad], [cursor pointerCursor]):
        ui.text("children follow their parent", [caption])

        ui.box([shapeSwatch], [background edgeColor]):
          ui.text("auto", [caption])

      ui.box([pad], [
        cursor crosshairCursor,
        active [
          cursor moveCursor
        ]
      ]):
        ui.text("press, hold and drag out", [caption])

    ui.checkbox(interaction.blocked, "Disable")

    ui.button("Not allowed", [primary], [
      disabled interaction.blocked,
      disabled [
        cursor notAllowedCursor
      ]
    ])

    ui.text("plain cursor over selectable text", [caption], [
      selectable true,
      cursor arrowCursor
    ])


proc dropDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Drag and drop"):
    ui.box([group]):
      let source = ui.box([pad]):
        ui.text("press here", [caption])

      let target = ui.box([pad]):
        ui.text("release here", [caption])

      if source.mouseDown:
        interaction.carrying = true

      if target.mouseUp and interaction.carrying:
        inc interaction.drops

      if not source.held:
        interaction.carrying = false

    ui.text("carrying " & $interaction.carrying & ", drops " & $interaction.drops, [caption])


const sampleFile = currentSourcePath().parentDir / "images" / "nimlogo.png"


proc dragPad(ui: var Ui; title: string): Handle =
  result = ui.box([pad, fruit], [width 132, height 56]):
    ui.text(title, [caption])

  ui.dragPreview(result):
    ui.text(title, [label])


proc dropBox(ui: var Ui; title, dropped: string): Handle =
  ui.box([pad, dropPad], [width 140, height 56]):
    ui.text(title, [caption])
    ui.text(if dropped.len > 0: dropped else: "nothing yet", [label], [textAlign TextAlign.center])


proc filesDemo(ui: var Ui; interaction: var Interaction) =
  ui.box([group]):
    let source = ui.dragPad("Drag this image")
    ui.dragSource(source, Files(paths: @[sampleFile]))

    let names = interaction.droppedFiles.mapIt(it.extractFilename).join(", ")
    let target = ui.dropBox("Drop files here", names)
    let drop = ui.dropTarget(target, Files)

    if drop.dropped:
      interaction.droppedFiles = drop.payload.paths


proc urlDemo(ui: var Ui; interaction: var Interaction) =
  ui.box([group]):
    let source = ui.dragPad("Drag this link")
    ui.dragSource(source, Url(address: "https://nim-lang.org"))

    let target = ui.dropBox("Drop a link here", interaction.droppedUrl)
    let drop = ui.dropTarget(target, Url)

    if drop.dropped:
      interaction.droppedUrl = drop.payload.address


proc textDemo(ui: var Ui; interaction: var Interaction) =
  ui.box([group]):
    let source = ui.dragPad("Drag this text")
    ui.dragSource(source, Text(content: "Hello from Impressive"))

    let target = ui.dropBox("Drop text here", interaction.droppedText)
    let drop = ui.dropTarget(target, Text)

    if drop.dropped:
      interaction.droppedText = drop.payload.content


proc systemDragDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Files, links and text"):
    ui.filesDemo(interaction)
    ui.urlDemo(interaction)
    ui.textDemo(interaction)
    ui.text("drag between the boxes, or to and from other apps", [caption])


proc scrollDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Scroll"):
    let area = ui.box([pad]):
      ui.text("scroll here: " & formatFloat(interaction.scrolled, ffDecimal, 1), [caption])
      ui.button("buttons take the scroll", [option])

    interaction.scrolled += area.scroll.y


proc contextMenuDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Context menu"):
    let area = ui.box([pad]):
      ui.text("right click for a menu", [caption])
      ui.text("chose: " & interaction.choice, [caption])

    ui.contextMenu(area, interaction.menu):
      for item in ["Copy", "Paste"]:
        if ui.menuItem(item, "Ctrl+" & item[0]).clicked:
          interaction.choice = item

      ui.separator()

      ui.menu("Transform"):
        for item in ["Rotate", "Mirror", "Scale"]:
          if ui.menuItem(item).clicked:
            interaction.choice = item

      ui.menuItem(interaction.pinned, "Pinned")
      ui.menuItem("Delete", enabled = false)


proc playLabel(widgets: Widgets): string =
  if widgets.playing:
    return "playing"

  "paused"


proc iconButtons(ui: var Ui; widgets: var Widgets) =
  ui.section("Icon buttons"):
    ui.box([group], [
      gap 12,
      align Align.center
    ]):
      let add = ui.iconButton(plusIcon)
      ui.tooltip(add, "Add one")

      if add.clicked:
        inc widgets.count

      let play = ui.iconButton(playIcon)
      ui.tooltip(play, "Play or pause")

      if play.clicked:
        widgets.playing = not widgets.playing

      let reset = ui.iconButton(closeIcon, [danger])
      ui.tooltip(reset, "Reset the count", delay = 1.0)

      if reset.clicked:
        widgets.count = 0

      let addTen = ui.iconButton(plusIcon, [large])
      ui.tooltip(addTen, "Add ten", rightOf(addTen, vec2(8, 0)))

      if addTen.clicked:
        widgets.count += 10

      let bookmark = ui.iconButton(checkIcon, [tint accentColor])
      ui.tooltip(bookmark, "Tinted by the call")

      let locked = ui.iconButton(closeIcon, [disabled true])
      ui.tooltip(locked, "Disabled: shown anyway")
      ui.text("count " & $widgets.count & ", " & widgets.playLabel, [caption])


proc loadLabel(widgets: Widgets): string =
  if widgets.loaded:
    return "Unload cover"

  "Load cover"


proc toggleCover(widgets: var Widgets) =
  widgets.loaded = not widgets.loaded

  if widgets.loaded:
    widgets.atlas.add(cover)
    return

  widgets.atlas.remove(cover)


proc fitted(ui: var Ui; name: string; mode: Fit) =
  ui.box([stack], [gap 6]):
    ui.image(cover, [picture], [fit mode])
    ui.text(name, [caption])


proc coverPictures(ui: var Ui; widgets: var Widgets) =
  if not widgets.loaded:
    ui.text("atlas.add(cover) at runtime", [caption])
    return

  ui.box([group], [
    gap 16,
    align Align.start
  ]):
    ui.keyed("fill"):
      ui.fitted("fill", fill)

    ui.keyed("contain"):
      ui.fitted("contain", contain)

    ui.keyed("cover"):
      ui.fitted("cover", Fit.cover)

    ui.box([stack], [gap 6]):
      if ui.image(cover, [], [
        width 160,
        radius 12
      ]).clicked:
        inc widgets.coverClicks

      ui.text("width 160, clicked " & $widgets.coverClicks, [caption])


proc images(ui: var Ui; widgets: var Widgets) =
  ui.section("Images"):
    if ui.button(widgets.loadLabel, [primary]).clicked:
      widgets.toggleCover()

    ui.coverPictures(widgets)


proc liveTexture(ui: var Ui) =
  ui.section("External texture"):
    ui.image(liveView, [picture], [
      width 192,
      height 192
    ])
    ui.text("a GL framebuffer texture, redrawn every frame, red marker at the top left", [caption], [
      width 192,
      wrap true
    ])


proc percentLabel(value: float32): string =
  $int(round(value * 100)) & "%"


proc horizontalSliders(ui: var Ui; widgets: var Widgets) =
  ui.box([stack], [gap 8]):
    if ui.slider(widgets.volume, 0, 1).changed:
      inc widgets.volumeChanges

    ui.text("volume " & widgets.volume.percentLabel & ", changes " & $widgets.volumeChanges, [caption])
    ui.slider(widgets.steps, 0, 10, step = 1, class = [large])
    ui.text("step 1: " & $int(widgets.steps), [caption])
    ui.slider(widgets.gain, 0, 1, style = [disabled true])
    ui.text("disabled", [caption])


proc verticalSliders(ui: var Ui; widgets: var Widgets) =
  ui.box([group], [gap 16]):
    for index in 0 ..< widgets.levels.len:
      ui.keyed(index):
        ui.slider(widgets.levels[index], 0, 1, orientation = vertical)


proc sliders(ui: var Ui; widgets: var Widgets) =
  ui.section("Sliders"):
    ui.box([group], [
      gap 32,
      align Align.start
    ]):
      ui.horizontalSliders(widgets)
      ui.verticalSliders(widgets)


proc horizontalBars(ui: var Ui; widgets: var Widgets) =
  ui.box([stack], [gap 8]):
    ui.progress(widgets.volume, 0, 1)
    ui.progress(widgets.volume, 0, 1, label = widgets.volume.percentLabel)
    ui.progress(widgets.steps, 0, 10, label = $int(widgets.steps) & " / 10", class = [large])
    ui.text("driven by the sliders above", [caption])
    ui.progress(widgets.seek, 0, 1, interactive = true, label = widgets.seek.percentLabel)
    ui.text("interactive: click or drag to seek", [caption])


proc verticalBars(ui: var Ui; widgets: Widgets) =
  ui.box([group], [gap 16]):
    for index in 0 ..< widgets.levels.len:
      ui.keyed(index):
        ui.progress(widgets.levels[index], 0, 1, orientation = vertical)


proc progressBars(ui: var Ui; widgets: var Widgets) =
  ui.section("Progress"):
    ui.box([group], [
      gap 32,
      align Align.start
    ]):
      ui.horizontalBars(widgets)
      ui.verticalBars(widgets)


proc checkboxes(ui: var Ui; widgets: var Widgets) =
  ui.box([stack], [gap 8]):
    if ui.checkbox(widgets.muted, "Mute").changed:
      inc widgets.toggles

    ui.checkbox(widgets.looping, "Loop")
    ui.checkbox(widgets.looping)
    ui.checkbox(widgets.muted, "Disabled", style = [disabled true])
    ui.text("toggles " & $widgets.toggles, [caption])


proc qualityRadios(ui: var Ui; widgets: var Widgets) =
  ui.box([stack], [gap 8]):
    ui.radioGroup("quality"):
      for option in Quality:
        ui.keyed(option):
          if ui.radio(widgets.quality, option, $option).changed:
            inc widgets.qualityChanges

    if ui.dropdown(widgets.quality, widgets.qualityList).changed:
      inc widgets.qualityChanges

    ui.text($widgets.quality & ", changes " & $widgets.qualityChanges, [caption])


proc toggles(ui: var Ui; widgets: var Widgets) =
  ui.section("Checkboxes, radios and dropdown"):
    ui.box([group], [
      gap 32,
      align Align.start
    ]):
      ui.checkboxes(widgets)
      ui.qualityRadios(widgets)


proc colors(ui: var Ui; widgets: var Widgets) =
  ui.section("Color picker"):
    ui.box([group], [
      gap 12,
      align Align.center
    ]):
      ui.colorButton(widgets.accent, widgets.accentPicker, alpha = false)
      ui.text("#" & widgets.accent.toHex, [caption])
      ui.colorButton(widgets.tint, widgets.tintPicker)
      ui.text("#" & widgets.tint.toHexAlpha, [caption])

    ui.colorPicker(widgets.tint, widgets.tintPicker)


proc collapsingHeaders(ui: var Ui; widgets: var Widgets) =
  ui.section("Collapsing headers"):
    ui.box([stack], [gap 8]):
      ui.collapsingHeader(widgets.renderOpen, "Rendering"):
        ui.slider(widgets.gain, 0, 1)
        ui.checkbox(widgets.looping, "Loop")

      let audio = ui.collapsingHeader(widgets.audioOpen, "Audio"):
        ui.slider(widgets.volume, 0, 1)
        ui.checkbox(widgets.muted, "Mute")

      if audio.changed:
        inc widgets.headerToggles

      ui.text("audio toggles " & $widgets.headerToggles, [caption])


proc separators(ui: var Ui) =
  ui.section("Separators"):
    ui.box([stack], [
      width 260,
      gap 8
    ]):
      ui.text("above a plain rule", [caption])
      ui.separator()
      ui.separator("Advanced")
      ui.text("below a titled rule", [caption])

      ui.box([], [
        direction Direction.row,
        align Align.center,
        gap 8
      ]):
        ui.button("Cut", [option])
        ui.button("Copy", [option])
        ui.separator()
        ui.button("Paste", [option])


proc greeting(inputs: TextInputs): string =
  if inputs.name.len == 0:
    return "type a name"

  "hello, " & inputs.name


proc basicInputs(ui: var Ui; inputs: var TextInputs) =
  ui.section("Text input"):
    let name = ui.textInput(inputs.name, "Name")

    if name.changed:
      inc inputs.changes

    ui.textInput(inputs.city, "City")
    ui.text(inputs.greeting & ", changes " & $inputs.changes, [caption])
    ui.text("name focused " & $name.focused, [caption])


proc commandInput(ui: var Ui; inputs: var TextInputs) =
  ui.section("Submit"):
    let command = ui.textInput(inputs.command, "Type a command and press Enter")

    if command.submitted and inputs.command.len > 0:
      inputs.history.add inputs.command
      inputs.command = ""

    for index in max(inputs.history.len - 5, 0) ..< inputs.history.len:
      ui.keyed(index):
        ui.text("> " & inputs.history[index], [caption])


proc longInputs(ui: var Ui; inputs: var TextInputs) =
  ui.section("Scrolling and Unicode", fitOverflow):
    ui.textInput(inputs.sentence)
    ui.textInput(inputs.scripts)
    ui.text(
      "arrows, home and end move, shift selects, ctrl moves and deletes by words, ctrl+a selects all, escape leaves",
      [caption], [wrap true]
    )
    ui.text(
      "ctrl+x, c and v cut, copy and paste, ctrl+z undoes, ctrl+shift+z redoes, double click selects a word," &
      " triple click everything, dragging a selection moves it",
      [caption], [wrap true]
    )


proc textAreas(ui: var Ui; inputs: var TextInputs) =
  ui.section("Text area", fitOverflow):
    ui.textArea(inputs.notes, inputs.notesOffset, "Notes")
    ui.text(
      "wraps lines; enter starts a new line, up, down, page up and page down move between lines",
      [caption], [wrap true]
    )
    ui.textArea(inputs.log, inputs.logOffset, style = [
      wrap false,
      height 100
    ])
    ui.text("wrap false scrolls sideways instead", [caption])


proc codeEditor(ui: var Ui; inputs: var TextInputs) =
  ui.section("Monospaced", fitOverflow):
    ui.textArea(inputs.code, inputs.codeOffset, style = [
      font mono,
      wrap false,
      height 360
    ])
    ui.text("font mono keeps columns aligned; long lines scroll sideways", [caption])


proc selectableTexts(ui: var Ui) =
  ui.section("Selectable text", fitOverflow):
    ui.text("Status: connected", [selectable true])
    ui.text("Session id: 7f3a-91c2-e0b4", [selectable true])
    ui.text(
      "selectable true lets a label be selected and copied: drag, double click a word, triple click everything," &
        " shift with arrows, home or end extends, ctrl+a selects all, ctrl+c copies, escape leaves",
      [caption], [
        wrap true,
        selectable true
      ]
    )


proc lockedInput(ui: var Ui; inputs: var TextInputs) =
  ui.section("Disabled", fitOverflow):
    ui.checkbox(inputs.locked, "Lock")
    ui.textInput(inputs.city, "City", style = [disabled inputs.locked])
    ui.textArea(inputs.notes, inputs.lockedOffset, "Notes", style = [
      disabled inputs.locked,
      height 60
    ])


proc initialTextInputs(): TextInputs =
  TextInputs(
    sentence: "Long values scroll inside the field to keep the caret in view: press End to jump to the end of this" &
      " sentence, Home to come back, or keep typing past the edge.",
    scripts: "日本語, 한국어, Ελληνικά, русский and emoji 👍🏽🎉",
    code: """
╔══════╤═══════╤═════╗
║ Name │ Type  │ Qty ║
╟──────┼───────┼─────╢
║ Iron │ Ore   │  12 ║
║ Oak  │ Wood  │  40 ║
╚══════╧═══════╧═════╝

import std/[strutils, tables]

type
  Token = object
    kind: TokenKind
    text: string
    line, column: int

  TokenKind = enum
    identifier, number, operator, newline

proc tokenize(source: string): seq[Token] =
  var line = 1
  var column = 1
  var index = 0

  while index < source.len:
    let character = source[index]

    case character
    of 'a'..'z', 'A'..'Z', '_':
      let start = index
      while index < source.len and source[index] in IdentChars:
        inc index
      result.add Token(kind: identifier, text: source[start ..< index], line: line, column: column)
      column += index - start
    of '0'..'9':
      let start = index
      while index < source.len and source[index] in Digits:
        inc index
      result.add Token(kind: number, text: source[start ..< index], line: line, column: column)
      column += index - start
    of '\n':
      result.add Token(kind: newline, line: line, column: column)
      inc line
      column = 1
      inc index
    of ' ':
      inc column
      inc index
    else:
      result.add Token(kind: operator, text: $character, line: line, column: column)
      inc column
      inc index

proc countIdentifiers(tokens: seq[Token]): CountTable[string] =
  for token in tokens:
    if token.kind == identifier:
      result.inc token.text

when isMainModule:
  let tokens = tokenize("let width = height * 2 + padding")
  for name, count in countIdentifiers(tokens):
    echo name.alignLeft(12), count
""",
    log: "[12:00:01] compiling example.nim with the opengl and nglfw features enabled\n[12:00:04] linking\n[12:00:05]" &
      " done, run ./example to open the showcase window, then open Examples, Text input to try the text area and its" &
      " keyboard shortcuts"
  )


const layoutPath = "layout.json"


proc activeTabs(active: string; tabs: varargs[string]): DockNode =
  result = dockTabs(tabs)
  result.active = active


proc initialDocking(): Docking =
  let examples = dockSplit(
    horizontal,
    0.43,
    activeTabs("Layout", "Layout", "Lines", "Interaction"),
    dockSplit(vertical, 0.4, dockGap(), activeTabs("Viewport", "Viewport", "Overlays"))
  )
  let reference = activeTabs("Widgets", "Widgets", "Text", "Text input", "Numbers and chips", "Lists")
  Docking(layout: dockLayout(dockSplit(horizontal, 0.7, examples, reference)))


const tickerMessage = "Every frame this paragraph changes, so its shape misses the cache and is shaped again. "


proc counters(ui: var Ui; frame: int) =
  ui.section("Counters"):
    ui.box([stack], [gap 12]):
      for line in 0 .. 1:
        ui.keyed(line):
          ui.box([group], [
            gap 12
          ]):
            for index in line * 4 + 1 .. line * 4 + 4:
              ui.keyed(index):
                ui.text($(frame * index mod 100000), [label], [
                  width 64
                ])


proc ticker(ui: var Ui; frame: int) =
  let start = frame mod tickerMessage.len
  let message = tickerMessage[start .. ^1] & tickerMessage[0 ..< start] & tickerMessage

  ui.section("Ticker", [overflow clip]):
    ui.box([], [
      width boxesWidth,
      height 48,
      overflow clip
    ]):
      ui.text(message, [paragraph], [
        wrap true
      ])


proc animatedSize(ui: var Ui; frame: int) =
  let size = 12 + float32(frame mod 40) / 2

  ui.section("Animated size", [overflow clip]):
    ui.box([], [
      width 140,
      height 40,
      overflow clip
    ]):
      ui.text("size " & formatFloat(size, ffDecimal, 1), [], [
        fontSize size
      ])


proc mixedScripts(ui: var Ui; frame: int) =
  ui.section("Mixed scripts"):
    ui.text("Grüße " & $frame & " 🙂 Привет " & $(frame * 7 mod 1000) & " 你好", [paragraph])


proc tick(state: var DynamicText) =
  let now = getMonoTime()

  if state.frame > 0:
    let seconds = (now - state.last).inNanoseconds.float / 1e9
    state.frameTime = if state.frameTime > 0: state.frameTime * 0.95 + seconds * 0.05 else: seconds

  state.last = now
  inc state.frame


proc frameRate(ui: var Ui; frameTime: float) =
  let framesPerSecond = if frameTime > 0: 1 / frameTime else: 0
  let rate = formatFloat(framesPerSecond, ffDecimal, 0) & " fps, "
  let duration = formatFloat(frameTime * 1000, ffDecimal, 2) & " ms"

  ui.section("Frame rate"):
    ui.text(rate & duration, [], [
      font mono,
      fontSize 24
    ])


const
  shortcutName = when defined(macosx): "Cmd" else: "Ctrl"
  repoIssues = "https://github.com/RowDaBoat/impressive/issues"
  repoRoadmap = "https://github.com/RowDaBoat/impressive/blob/main/roadmap.md"


proc follow(links: var Links; url: string) =
  if url.len == 0:
    return

  links.opened = url
  openDefaultBrowser(url)


proc linkTooltip(ui: var Ui; target: Handle) =
  if target.hoveredLink.len > 0:
    ui.tooltip(target, target.hoveredLink)


proc copyLinkMenu(ui: var Ui; target: Handle; links: var Links) =
  let opening = target.clicked(MouseButton.right) and target.hoveredLink.len > 0

  if opening:
    links.menuLink = target.hoveredLink

  ui.contextMenu(links.menu, opening):
    if ui.menuItem("Copy link").clicked:
      ui.clipboardText = links.menuLink
      links.copied = links.menuLink


proc linkedText(ui: var Ui; links: var Links) =
  ui.section("Auto-linked text"):
    let about = ui.text(
      "Impressive lives at https://github.com/RowDaBoat/impressive, Nim at https://nim-lang.org (docs at" &
        " https://nim-lang.org/docs/lib.html). Long links wrap with the text:" &
        " https://github.com/RowDaBoat/impressive/blob/main/src/impressive/widgets/hyperlinks.nim.",
      [paragraph], [
        wrap true,
        autoLink true
      ]
    )
    links.follow(about.clickedLink)
    ui.linkTooltip(about)
    ui.copyLinkMenu(about, links)
    let selectableLabel = "Selectable text opens links on " & shortcutName & "+click: " & repoIssues
    let selectableText = ui.text(selectableLabel, [paragraph], [
      selectable true,
      autoLink true
    ])
    links.follow(selectableText.clickedLink)
    let quietText = ui.text("Rules restyle them: " & repoRoadmap, [paragraph, quiet], [
      autoLink true
    ])
    links.follow(quietText.clickedLink)
    ui.text("opened: " & links.opened & ", copied: " & links.copied, [caption])
    ui.text("hover shows the URL, right click copies it", [caption])
    ui.text("Tab enters a text once, arrows move between its links", [caption])


proc linkWidgets(ui: var Ui; links: var Links) =
  ui.section("Link widget"):
    ui.box([], [
      gap 16
    ]):
      links.follow(ui.link("Nim manual", "https://nim-lang.org/docs/manual.html").clickedLink)
      links.follow(ui.link("https://nim-lang.org").clickedLink)
      links.follow(ui.link("Quiet link", repoRoadmap, [quiet]).clickedLink)

    ui.text("ui.link is a Tab stop, Enter opens it", [caption])


proc linkedInputs(ui: var Ui; links: var Links) =
  ui.section("Links in inputs", fitOverflow):
    links.follow(ui.textInput(links.website, "Website", style = [autoLink true]).clickedLink)
    let area = ui.textArea(links.message, links.messageOffset, "Message", style = [
      autoLink true,
      height 90
    ])
    links.follow(area.clickedLink)
    ui.text(shortcutName & "+click opens a link, a plain click places the caret", [caption])


const
  sceneNodes = [
    "Camera", "Sun", "Sky", "Terrain", "Water", "Player", "Sword", "Shield", "Torch", "Campfire",
    "Tree 1", "Tree 2", "Tree 3", "Rock 1", "Rock 2", "Bridge", "House", "Door", "Window", "Chest",
    "Lantern", "Fence", "Well", "Cart", "Barrel"
  ]
  tracks = ["Intro", "Morning", "Rain", "Market", "Chase", "Night", "Ending"]


proc sceneRow(ui: var Ui; selections: var Selections; index: int) =
  let name = sceneNodes[index]
  let row = ui.selectable(selections.nodes, name):
    ui.text(name, [], [
      grow 1
    ])
    ui.checkbox(selections.locked[index], "Locked")

  if row.activated:
    selections.opened = name


let listCaption = [
  width 320,
  wrap true
]


proc outliner(ui: var Ui; selections: var Selections) =
  ui.section("Outliner"):
    ui.checkbox(selections.nodes.multiple, "Multiple selection")

    ui.list(selections.nodes, selections.nodesScroll):
      for index in 0 ..< sceneNodes.len:
        ui.sceneRow(selections, index)

    ui.text("selected: " & selections.nodes.selection.join(", "), [caption], listCaption)
    ui.text("opened: " & selections.opened, [caption], listCaption)
    ui.text(shortcutName & "+click toggles, Shift+click adds a range, drag selects rows", [caption], listCaption)
    ui.text("arrows move, Shift+arrows extend, " & shortcutName & "+A selects all, Enter or double click opens",
      [caption], listCaption)


proc playlist(ui: var Ui; selections: var Selections) =
  ui.section("Playlist"):
    let list = ui.list(selections.tracks, selections.tracksScroll):
      for index, track in tracks:
        if ui.selectable(selections.tracks, index, track).activated:
          selections.playing = index

    if list.changed:
      selections.playing = -1

    let playing = if selections.playing >= 0: tracks[selections.playing] else: "nothing"
    ui.text("single selection, double click plays: " & playing, [caption], listCaption)


proc initialLayoutExample(): LayoutExample =
  LayoutExample(
    window: WindowState(
      open: true,
      position: vec2(60, 120),
      size: vec2(720, 560)
    ),
    boxesOpen: true,
    blur: 4,
    shadowBlur: 8,
    shadowOffset: 6,
    feather: 16,
    backdropBlur: 12,
    backdropOpacity: 1,
    slicesOpen: true,
    justifyOpen: true,
    growOpen: true
  )


proc layoutWindow(ui: var Ui; state: var State) =
  ui.window(state.layout.window, "Layout", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.layout.boxesOpen, "Boxes", [foldout]):
      ui.box([stack], [gap 16]):
        ui.boxes()
        ui.boxShadows()
        ui.frostedGlass(state.layout)
        ui.blurredLayers(state.layout)
        ui.contentShadows(state.layout)
        ui.featheredEdges(state.layout)

    ui.collapsingHeader(state.layout.slicesOpen, "9-slices", [foldout]):
      ui.sliceDemo()

    ui.collapsingHeader(state.layout.justifyOpen, "Justify and align", [foldout]):
      ui.justifyAndAlign()

    ui.collapsingHeader(state.layout.growOpen, "Grow, gap and overflow", [foldout]):
      ui.growAndOverflow(state)


proc initialWidgetsExample(): WidgetsExample =
  WidgetsExample(
    window: WindowState(
      open: true,
      position: vec2(90, 150),
      size: vec2(720, 560)
    ),
    buttonsOpen: true,
    slidersOpen: true,
    togglesOpen: true,
    colorsOpen: true,
    headersOpen: true,
    imagesOpen: true,
    disabledOpen: true
  )


proc widgetsWindow(ui: var Ui; state: var State) =
  ui.window(state.widgetsExample.window, "Widgets", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.widgetsExample.buttonsOpen, "Buttons", [foldout]):
      ui.box([stack], [gap 16]):
        ui.buttons(state)
        ui.iconButtons(state.widgets)

    ui.collapsingHeader(state.widgetsExample.slidersOpen, "Sliders and progress", [foldout]):
      ui.box([stack], [gap 16]):
        ui.sliders(state.widgets)
        ui.progressBars(state.widgets)

    ui.collapsingHeader(state.widgetsExample.togglesOpen, "Checkboxes, radios and dropdown", [foldout]):
      ui.toggles(state.widgets)

    ui.collapsingHeader(state.widgetsExample.colorsOpen, "Color picker", [foldout]):
      ui.colors(state.widgets)

    ui.collapsingHeader(state.widgetsExample.headersOpen, "Collapsing headers and separators", [foldout]):
      ui.box([stack], [gap 16]):
        ui.collapsingHeaders(state.widgets)
        ui.separators()

    ui.collapsingHeader(state.widgetsExample.imagesOpen, "Images and external texture", [foldout]):
      ui.box([stack], [gap 16]):
        ui.images(state.widgets)
        ui.liveTexture()

    ui.collapsingHeader(state.widgetsExample.disabledOpen, "Disabled", [foldout]):
      ui.disabledWidgets(state)


proc initialTextExample(): TextExample =
  TextExample(
    window: WindowState(
      open: true,
      position: vec2(120, 180),
      size: vec2(720, 560)
    ),
    fontsOpen: true,
    unicodeOpen: true,
    dynamicOpen: true,
    linksOpen: true
  )


proc textWindow(ui: var Ui; state: var State) =
  ui.window(state.textExample.window, "Text", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.textExample.fontsOpen, "Fonts and text", [foldout]):
      ui.box([stack], [gap 16]):
        ui.fonts()
        ui.textDemo()

    ui.collapsingHeader(state.textExample.unicodeOpen, "Unicode", [foldout]):
      ui.box([stack], [gap 16]):
        ui.scripts()
        ui.hanForms()
        ui.emoji()
        ui.mixedText()

    ui.collapsingHeader(state.textExample.dynamicOpen, "Dynamic text", [foldout]):
      ui.box([stack], [gap 16]):
        ui.frameRate(state.dynamicText.frameTime)
        ui.counters(state.dynamicText.frame)
        ui.ticker(state.dynamicText.frame)
        ui.animatedSize(state.dynamicText.frame)
        ui.mixedScripts(state.dynamicText.frame)

    ui.collapsingHeader(state.textExample.linksOpen, "Links", [foldout]):
      ui.box([stack], [gap 16]):
        ui.linkedText(state.links)
        ui.linkWidgets(state.links)


proc initialTextInputExample(): TextInputExample =
  TextInputExample(
    window: WindowState(
      open: true,
      position: vec2(150, 210),
      size: vec2(720, 560)
    ),
    inputsOpen: true,
    areasOpen: true,
    selectableOpen: true,
    linksOpen: true
  )


proc textInputWindow(ui: var Ui; state: var State) =
  ui.window(state.textInputExample.window, "Text input", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.textInputExample.inputsOpen, "Text inputs", [foldout]):
      ui.box([stack], [gap 16]):
        ui.basicInputs(state.textInputs)
        ui.commandInput(state.textInputs)
        ui.longInputs(state.textInputs)

    ui.collapsingHeader(state.textInputExample.areasOpen, "Text areas", [foldout]):
      ui.box([stack], [gap 16]):
        ui.textAreas(state.textInputs)
        ui.codeEditor(state.textInputs)

    ui.collapsingHeader(state.textInputExample.selectableOpen, "Selectable and disabled", [foldout]):
      ui.box([stack], [gap 16]):
        ui.selectableTexts()
        ui.lockedInput(state.textInputs)

    ui.collapsingHeader(state.textInputExample.linksOpen, "Links in inputs", [foldout]):
      ui.linkedInputs(state.links)


proc initialInteractionExample(): InteractionExample =
  InteractionExample(
    window: WindowState(
      open: true,
      position: vec2(180, 240),
      size: vec2(720, 560)
    ),
    mouseOpen: true,
    dragOpen: true,
    menuOpen: true
  )


proc interactionWindow(ui: var Ui; state: var State) =
  ui.window(state.interactionExample.window, "Interaction", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.interactionExample.mouseOpen, "Mouse buttons and click-through", [foldout]):
      ui.box([stack], [gap 16]):
        ui.mouseButtonsDemo(state.interaction)
        ui.clickThroughDemo(state.interaction)
        ui.cursorsDemo(state.interaction)

    ui.collapsingHeader(state.interactionExample.dragOpen, "Drag and drop, and scroll", [foldout]):
      ui.box([stack], [gap 16]):
        ui.dropDemo(state.interaction)
        ui.systemDragDemo(state.interaction)
        ui.scrollDemo(state.interaction)

    ui.collapsingHeader(state.interactionExample.menuOpen, "Context menu", [foldout]):
      ui.contextMenuDemo(state.interaction)


proc initialOverlaysExample(): OverlaysExample =
  OverlaysExample(
    window: WindowState(
      open: true,
      position: vec2(210, 270),
      size: vec2(720, 560)
    ),
    overlaysOpen: true,
    modalOpen: true
  )


proc overlaysWindow(ui: var Ui; state: var State) =
  ui.window(state.overlaysExample.window, "Overlays", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.overlaysExample.overlaysOpen, "Dropdowns, tooltips and popups", [foldout]):
      ui.overlayDemo(state)

    ui.collapsingHeader(state.overlaysExample.modalOpen, "Modal", [foldout]):
      ui.renameModal(state.rename)


proc acceptDrop[T](ui: var Ui; target: Handle; kind: typedesc[T]; shelf, index: int; pending: var ShelfDrop) =
  let drop = ui.dropTarget(target, T)
  let row = index >= 0
  let slot = if row: drop.insertion(index) else: -1

  if row:
    ui.dropMarker(drop)

  if not drop.dropped:
    return

  when T is ShelfItems:
    pending = ShelfDrop(found: true, origin: drop.payload.shelf, shelf: shelf, index: slot, names: drop.payload.names)
  elif T is string:
    pending = ShelfDrop(found: true, origin: -1, shelf: shelf, index: slot, names: @[drop.payload])


proc draggedLabel(names: seq[string]): string =
  if names.len == 1:
    return names[0]

  $names.len & " fruits"


proc shelfRow(ui: var Ui; shelves: var Shelves; shelf, index: int) =
  let name = shelves.items[shelf][index]
  let row = ui.selectable(shelves.selections[shelf], name, name)
  let names = shelves.selections[shelf].dragged(name)
  ui.dragSource(row, ShelfItems(shelf: shelf, names: names))

  ui.dragPreview(row):
    ui.text(draggedLabel(names), [label])

  ui.acceptDrop(row, ShelfItems, shelf, index, shelves.pending)
  ui.acceptDrop(row, string, shelf, index, shelves.pending)


proc shelfList(ui: var Ui; shelves: var Shelves; shelf: int) =
  let list = ui.list(shelves.selections[shelf], shelves.scrolls[shelf], [tray]):
    for index in 0 ..< shelves.items[shelf].len:
      ui.shelfRow(shelves, shelf, index)

  ui.acceptDrop(list, ShelfItems, shelf, -1, shelves.pending)
  ui.acceptDrop(list, string, shelf, -1, shelves.pending)


proc newFruit(ui: var Ui; shelves: Shelves) =
  let name = "Fruit " & $(shelves.added + 1)
  let source = ui.box([fruit]):
    ui.text("Drag a new fruit", [label])

  ui.dragSource(source, name)

  ui.dragPreview(source):
    ui.text(name, [label])


proc remove(list: var seq[string]; names: openArray[string]) =
  var kept: seq[string]

  for name in list:
    if name notin names:
      kept.add name

  list = kept


proc applyDrop(shelves: var Shelves) =
  let drop = shelves.pending
  shelves.pending = ShelfDrop()

  if not drop.found:
    return

  let index = if drop.index < 0: shelves.items[drop.shelf].len else: drop.index

  if drop.origin < 0:
    inc shelves.added

  if drop.origin >= 0 and drop.origin != drop.shelf:
    shelves.items[drop.origin].remove(drop.names)
    shelves.selections[drop.origin].clear()

  shelves.items[drop.shelf].moveTo(drop.names, index)
  shelves.selections[drop.shelf].select(drop.names)


proc shelvesDemo(ui: var Ui; shelves: var Shelves) =
  ui.section("Drag and drop"):
    ui.box([group]):
      ui.shelfList(shelves, 0)
      ui.shelfList(shelves, 1)

    ui.newFruit(shelves)
    shelves.applyDrop()
    ui.text("drag rows to reorder them or move them to the other list, selected rows move together", [caption],
      listCaption)
    ui.text("drop the new fruit on a list, Escape cancels a drag", [caption], listCaption)


const
  longListRows = 10_000
  longListRowHeight = 24'f32


let longListItems = toSeq(0 ..< longListRows)


proc longRows(ui: var Ui; selection: var Selection[int]; scroll: var Vec2) =
  ui.section("Long list"):
    ui.longList(selection, scroll, longListItems, longListRowHeight, [], [height 288], row):
      let text = "Row " & $(row + 1) & " of " & $longListRows
      ui.selectableLabel(selection, row, text, [], [height longListRowHeight, padding(4, 8), fontSize 14])

    ui.text($longListRows & " rows, only the ones in view are built, arrows and Home/End move the selection",
      [caption], listCaption)


proc initialListsExample(): ListsExample =
  ListsExample(
    window: WindowState(
      open: true,
      position: vec2(240, 300),
      size: vec2(720, 560)
    ),
    outlinerOpen: true,
    playlistOpen: true,
    shelvesOpen: true,
    longListOpen: true,
    longListSelection: Selection[int](multiple: true),
    shelves: Shelves(
      items: [
        @["Apple", "Banana", "Cherry", "Date", "Elderberry", "Fig"],
        @["Grape", "Kiwi", "Lemon"]
      ],
      selections: [
        Selection[string](multiple: true),
        Selection[string](multiple: true)
      ]
    )
  )


proc listsWindow(ui: var Ui; state: var State) =
  ui.window(state.listsExample.window, "Lists", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.listsExample.outlinerOpen, "Outliner", [foldout]):
      ui.outliner(state.selections)

    ui.collapsingHeader(state.listsExample.playlistOpen, "Playlist", [foldout]):
      ui.playlist(state.selections)

    ui.collapsingHeader(state.listsExample.shelvesOpen, "Drag and drop", [foldout]):
      ui.shelvesDemo(state.listsExample.shelves)

    ui.collapsingHeader(state.listsExample.longListOpen, "Long list", [foldout]):
      ui.longRows(state.listsExample.longListSelection, state.listsExample.longListScroll)


proc initialLinesExample(): LinesExample =
  LinesExample(
    window: WindowState(
      open: true,
      position: vec2(270, 330),
      size: vec2(720, 560)
    ),
    graphOpen: true
  )


proc linesWindow(ui: var Ui; state: var State) =
  ui.window(state.linesExample.window, "Lines", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.linesExample.graphOpen, "Node graph", [foldout]):
      ui.nodeGraph(state)


proc initialViewportExample(): ViewportExample =
  ViewportExample(
    window: WindowState(
      open: true,
      position: vec2(300, 120),
      size: vec2(720, 560)
    ),
    tool: translateTool,
    grid: true,
    occluded: true,
    camera: OrbitCamera(yaw: 0.6, pitch: 0.45, distance: 6),
    size: vec2(1, 1),
    cube: translate(vec3(0, 0.5, 0)),
    lastDrag: "nothing dragged yet"
  )


proc updateCamera(example: var ViewportExample) =
  let camera = example.camera
  let direction = vec3(sin(camera.yaw) * cos(camera.pitch), sin(camera.pitch), cos(camera.yaw) * cos(camera.pitch))
  let target = vec3(0, 0.5, 0)
  let aspect = max(example.size.x, 1) / max(example.size.y, 1)
  example.view = lookAt(target + direction * camera.distance, target)
  example.projection = perspective(45'f32, aspect, 0.1'f32, 200'f32)


proc name(tool: ViewportTool): string =
  case tool
  of translateTool: "Translate"
  of rotateTool: "Rotate"
  of scaleTool: "Scale"
  of shapesTool: "Shapes"
  of noTool: "None"


template toolButton(ui: var Ui; name: string; chosen: bool): Handle =
  ui.button(name, if chosen: @[tool, chosenTool] else: @[tool])


proc toolButtons(ui: var Ui; example: var ViewportExample) =
  for tool in ViewportTool:
    ui.keyed(tool):
      if ui.toolButton(tool.name, example.tool == tool).clicked:
        example.tool = tool


proc resetCube(example: var ViewportExample) =
  example.undo.add example.cube
  example.cube = initialViewportExample().cube
  example.lastDrag = "reset"


proc undoDrag(example: var ViewportExample) =
  if example.undo.len == 0:
    return

  example.cube = example.undo.pop()
  example.lastDrag = "undo, " & $example.undo.len & " left"


proc viewportToolbar(ui: var Ui; example: var ViewportExample) =
  ui.box([toolbar]):
    ui.toolButtons(example)

  ui.box([toolbar]):
    if ui.toolButton("Local", example.space == localSpace).clicked:
      example.space = if example.space == localSpace: worldSpace else: localSpace

    if ui.toolButton("Grid", example.grid).clicked:
      example.grid = not example.grid

    if ui.toolButton("Occlusion", example.occluded).clicked:
      example.occluded = not example.occluded

    if ui.button("Undo", [tool]).clicked:
      example.undoDrag()

    if ui.button("Reset", [tool]).clicked:
      example.resetCube()


proc applyDrag(example: var ViewportExample; drag: GizmoDrag; summary: string) =
  if drag.started:
    example.dragStart = example.cube

  if drag.changed:
    example.cube = drag.delta * example.dragStart
    example.lastDrag = summary

  if drag.finished and example.cube != example.dragStart:
    example.undo.add example.dragStart


proc rounded(value: float32): string =
  formatFloat(value, ffDecimal, 2)


proc rounded(vector: Vec3): string =
  vector.x.rounded & ", " & vector.y.rounded & ", " & vector.z.rounded


proc translateCube(example: var ViewportExample; gizmos: Gizmos; paint: ManipulatorPaint) =
  let drag = gizmos.translate(example.cube, example.space, paint = paint)
  example.applyDrag(drag, "offset " & drag.offset.rounded)


proc rotateCube(example: var ViewportExample; gizmos: Gizmos; paint: ManipulatorPaint) =
  let drag = gizmos.rotate(example.cube, example.space, paint = paint)
  example.applyDrag(drag, "angle " & radToDeg(drag.angle).rounded & " around " & drag.axis.rounded)


proc scaleCube(example: var ViewportExample; gizmos: Gizmos; paint: ManipulatorPaint) =
  let drag = gizmos.scale(example.cube, paint = paint)
  example.applyDrag(drag, "factors " & drag.factors.rounded)


proc shapePaint(tint: Color): Paint =
  Paint(stroke: tint, fill: color(tint.r, tint.g, tint.b, 0.25))


proc roundShapes(gizmos: Gizmos) =
  gizmos.matrix = translate(vec3(-2.2, 0.5, 0))
  gizmos.sphere(0.5, color(0.95, 0.45, 0.4, 1).shapePaint)
  gizmos.matrix = translate(vec3(-2.2, 0, 1.4))
  gizmos.hemisphere(0.5, color(0.95, 0.65, 0.3, 1).shapePaint)
  gizmos.matrix = translate(vec3(-0.8, 0.5, 1.6))
  gizmos.cylinder(0.35, 1, color(0.95, 0.85, 0.35, 1).shapePaint, caps = false)
  gizmos.matrix = translate(vec3(0.5, 0.6, 1.7))
  gizmos.capsule(0.25, 0.7, color(0.5, 0.85, 0.4, 1).shapePaint)
  gizmos.matrix = translate(vec3(1.8, 0.5, 1.4))
  gizmos.cone(0.5, 0.2, 1, color(0.35, 0.8, 0.8, 1).shapePaint)


proc flatShapes(gizmos: Gizmos) =
  gizmos.matrix = translate(vec3(-2.2, 0.01, -1.6))
  gizmos.circle(0.6, color(0.4, 0.6, 1, 1).shapePaint)
  gizmos.matrix = translate(vec3(0, 0.5, -1.8)) * rotateX(PI.float32 / 2)
  gizmos.plane(vec2(1.6, 1), color(0.65, 0.5, 1, 1).shapePaint)
  gizmos.matrix = translate(vec3(2.2, 0.01, -1.6))
  gizmos.polyline([
    vec3(0, 0, -0.6), vec3(-0.2, 0, -0.2), vec3(-0.6, 0, 0), vec3(-0.2, 0, 0.2),
    vec3(0, 0, 0.6), vec3(0.2, 0, 0.2), vec3(0.6, 0, 0), vec3(0.2, 0, -0.2)
  ], color(0.95, 0.5, 0.8, 1).shapePaint, closed = true)


proc solidShapes(gizmos: Gizmos; cube: Mat4) =
  gizmos.matrix = cube
  gizmos.box(vec3(1.15, 1.15, 1.15), Paint(stroke: white))
  gizmos.matrix = translate(vec3(2.3, 0, 0))
  gizmos.mesh([
    vec3(-0.5, 0, -0.5), vec3(0.5, 0, -0.5), vec3(0.5, 0, 0.5), vec3(-0.5, 0, 0.5), vec3(0, 1, 0)
  ], [0, 1, 2, 0, 2, 3, 1, 0, 4, 2, 1, 4, 3, 2, 4, 0, 3, 4], color(0.8, 0.8, 0.85, 1).shapePaint)


proc arrowShapes(gizmos: Gizmos) =
  let yellow = color(1, 0.85, 0.3, 1)
  gizmos.matrix = mat4()
  gizmos.bezier([
    knot(vec3(-2.2, 1.1, 0), after = vec3(-2, 2.4, 0)),
    knot(vec3(0, 2, 0), before = vec3(-0.8, 2, 0), after = vec3(0.8, 2, 0)),
    knot(vec3(2.3, 1.2, 0), before = vec3(2.2, 2.4, 0))
  ], Paint(stroke: yellow, strokeWidth: 2), arrowTail = arrow(0.15, 0.05), arrowHead = arrow(0.25, 0.08))
  gizmos.line(vec3(-1, 0.02, 2.4), vec3(1, 0.02, 2.4), Paint(stroke: yellow), arrowHead = arrow(0.2, 0.06))


proc shapeGallery(gizmos: Gizmos; example: var ViewportExample) =
  gizmos.solidShapes(example.cube)
  gizmos.flatShapes()
  gizmos.roundShapes()
  gizmos.arrowShapes()
  gizmos.matrix = translate(vec3(0, 2, 0))

  let handle = gizmos.grip("handle"):
    gizmos.sphere(0.1, Paint(fill: white, strokeWidth: 0))

  if handle.clicked:
    example.lastDrag = "clicked the handle on the curve"


proc sceneGizmos(ui: var Ui; example: var ViewportExample) =
  let depth = if example.occluded: sceneDepth else: Image()
  let gizmos = ui.gizmos(example.view, example.projection, depth, negativeOneToOne)
  let paint = ManipulatorPaint(behind: 0.35)

  if example.grid:
    gizmos.grid(step = 0.5, majorEvery = 4, fade = 30)

  case example.tool
  of translateTool: example.translateCube(gizmos, paint)
  of rotateTool: example.rotateCube(gizmos, paint)
  of scaleTool: example.scaleCube(gizmos, paint)
  of shapesTool: gizmos.shapeGallery(example)
  of noTool: discard


proc orbit(camera: var OrbitCamera; motion: Vec2; scroll: float32) =
  camera.yaw -= motion.x * 0.01
  camera.pitch = clamp(camera.pitch + motion.y * 0.01, -1.5, 1.5)
  camera.distance = clamp(camera.distance * pow(1.1, -scroll), 2, 40)


proc sceneViewport(ui: var Ui; example: var ViewportExample) =
  let scene = ui.box([sceneBox], [backgroundImage(sceneView, slices(0))]):
    ui.sceneGizmos(example)

  example.camera.orbit(scene.dragDelta, scene.scroll.y)
  let size = ui.area(scene).size

  if size.x > 0 and size.y > 0:
    example.size = size


proc viewportWindow(ui: var Ui; example: var ViewportExample) =
  ui.window(example.window, "Viewport", [
    minWidth 440,
    gap 8
  ]):
    ui.viewportToolbar(example)
    ui.sceneViewport(example)
    ui.text(example.lastDrag & " | drag a handle, or the background to orbit, scroll to zoom", [caption])


template field(ui: var Ui; name: string; body: untyped) =
  ui.box([fieldRow]):
    ui.text(name, [label])
    body


proc numberFields(ui: var Ui; numbers: var Numbers) =
  ui.section("Number fields", fitOverflow):
    ui.field("count 0..100"):
      if ui.intInput(numbers.count, 0, 100).changed:
        inc numbers.commits

    ui.field("ratio"):
      if ui.floatInput(numbers.ratio, decimals = 3).changed:
        inc numbers.commits

    ui.text("count " & $numbers.count & ", ratio " & $numbers.ratio & ", commits " & $numbers.commits, [caption])
    ui.text(
      "Enter, Tab or clicking away commits, Escape goes back to the last value, values out of range are clamped",
      [caption], [wrap true]
    )


proc expressionFields(ui: var Ui; numbers: var Numbers) =
  ui.section("Math expressions", fitOverflow):
    ui.field("seconds"):
      ui.intInput(numbers.seconds, 0)

    ui.field("price"):
      ui.floatInput(numbers.price, 0, decimals = 2)

    ui.field("angle"):
      ui.floatInput(numbers.angle, decimals = 4)

    ui.text(
      "try 2*60 + 30, 19.99 * 3 * 1.21, pi/4 or atan2(1, 2); a red border means the text doesn't parse yet",
      [caption], [wrap true]
    )
    ui.text(
      "+ - * / % ^ and parentheses, pi, tau, e, sqrt, abs, sin, cos, tan, asin, acos, atan, atan2, floor, ceil," &
        " round, min, max, pow, ln, log, exp, deg, rad",
      [caption], [wrap true]
    )


proc vectorFields(ui: var Ui; numbers: var Numbers) =
  ui.section("Vector input", fitOverflow):
    ui.field("position"):
      ui.vectorInput(numbers.position)

    ui.field("size"):
      ui.vectorInput(numbers.size, 0, decimals = 0)

    ui.field("tint 0..1"):
      ui.vectorInput(numbers.tint, 0, 1, decimals = 2)

    ui.field("uv, no accents"):
      ui.vectorInput(numbers.uv, decimals = 2, accents = false)

    ui.text(
      "one field per component, each one takes expressions; a box behind each field marks X Y Z W or R G B A," &
        " recolored by the componentAccent and componentX, Y, Z or W rules, accents = false turns them off",
      [caption], [wrap true]
    )


proc matrixFields(ui: var Ui; numbers: var Numbers) =
  ui.section("Matrix input", fitOverflow):
    ui.matrixInput(numbers.transform, decimals = 2)

    if ui.button("Identity", [secondary], [alignSelf Align.start]).clicked:
      numbers.transform = mat4()

    ui.matrixInput(numbers.normal)
    ui.text("rows on screen, vmath stores columns: a translation sits in the last column", [caption])


proc dragFields(ui: var Ui; numbers: var Numbers) =
  ui.section("Drag to scrub", fitOverflow):
    ui.field("opacity 0..1"):
      ui.dragFloat(numbers.opacity, 0.005, 0, 1)

    ui.field("frames 0..240"):
      ui.dragInt(numbers.frames, 0.25, 0, 240)

    ui.field("offset"):
      ui.dragVector(numbers.offset)

    ui.field("pivot"):
      ui.dragVector(numbers.pivot, 0.005, decimals = 3)

    ui.field("rect"):
      ui.dragVector(numbers.rect, 1, decimals = 0)

    ui.text(
      "drag sideways to change a value, hold Shift to go slower; click without dragging to type a value or an" &
        " expression, Tab moves through the fields",
      [caption], [wrap true]
    )


proc fillFields(ui: var Ui; numbers: var Numbers) =
  ui.section("Fill bars", fitOverflow):
    ui.field("volume 0..1"):
      ui.fillFloat(numbers.volume, 0, 1)

    ui.field("progress %"):
      ui.fillInt(numbers.progress, 0, 100)

    ui.field("warmth, warm"):
      ui.fillFloat(numbers.warmth, -1, 1, class = [warm])

    ui.field("balance, centered"):
      ui.fillFloat(numbers.balance, -1, 1, centered = true)

    ui.field("exposure, colors"):
      ui.fillFloat(numbers.exposure, -3, 3, 1, centered = true,
        negativeColor = color(0.25, 0.45, 1.00, 0.55),
        positiveColor = color(1.00, 0.70, 0.20, 0.55))

    ui.field("pan, centered"):
      ui.fillInt(numbers.pan, -100, 100, centered = true)

    ui.field("brightness, click"):
      ui.fillFloat(numbers.brightness, 0, 1, clickToSet = true)

    ui.text(
      "drag to set the value where the pointer is, hold Shift to go slower, click to type; fillBar rules color" &
        " the bar, the third field recolors it through its own class",
      [caption], [wrap true]
    )
    ui.text(
      "centered = true fills from zero towards either side; the fillNegative and fillPositive classes color each" &
        " side, here a theme rule makes the negative side red, and negativeColor and positiveColor pick them per" &
        " field, as exposure does; with clickToSet = true a click sets the value where the pointer is and a double" &
        " click types, as brightness does",
      [caption], [wrap true]
    )


proc stepperFields(ui: var Ui; numbers: var Numbers) =
  ui.section("Stepper", fitOverflow):
    ui.field("quantity 0..20"):
      ui.stepper(numbers.quantity, 1, 0, 20)

    ui.field("temperature"):
      ui.stepper(numbers.temperature, 0.5, -10, 40, decimals = 1)

    ui.field("grid, snaps"):
      ui.stepper(numbers.grid, 0.25, 0, 10, decimals = 2, snap = true)

    ui.text(
      "hold − or + to repeat, a button at its limit is disabled; up and down step, page up and page down step by" &
        " ten; with snap = true a typed value rounds to the nearest step, try 1.3 in the grid",
      [caption], [wrap true]
    )


proc chipFields(ui: var Ui; numbers: var Numbers) =
  ui.section("Text field chips", fitOverflow):
    ui.chipInput(numbers.tags, numbers.tag, "Add tags")
    ui.text("tags: " & numbers.tags.join(", "), [caption])
    ui.chipInput(numbers.recipients, numbers.recipient, "To", {',', ';', ' '})
    ui.chipInput(numbers.keywords, numbers.keyword, "Keywords, split by semicolons", {';'}, chipOnBlur = false)
    ui.text(
      "Enter or a comma turns the text into a chip, and so does leaving the field with text in it; × removes" &
        " one, Backspace in an empty field removes the last, pasting a list splits it; the second field splits on" &
        " commas, spaces and semicolons, the third only on semicolons and keeps its text when it loses focus",
      [caption], [wrap true]
    )


proc lockedNumbers(ui: var Ui; numbers: var Numbers) =
  ui.section("Disabled", fitOverflow):
    ui.checkbox(numbers.locked, "Lock")

    ui.box([stack], [
      gap 8,
      disabled numbers.locked
    ]):
      ui.field("count"):
        ui.stepper(numbers.lockedCount, 1, 0, 10)

      ui.field("opacity"):
        ui.dragFloat(numbers.lockedOpacity, 0.005, 0, 1)

      ui.field("fill"):
        ui.fillFloat(numbers.lockedFill, 0, 1)

      ui.chipInput(numbers.lockedTags, numbers.lockedTag, "Add tags")


proc initialNumbers(): Numbers =
  Numbers(
    count: 12,
    ratio: 0.25,
    seconds: 90,
    price: 19.99,
    angle: 0.7854,
    position: vec3(1, 2, 3),
    size: vec2(640, 480),
    tint: vec4(1, 0.5, 0.2, 1),
    transform: translate(vec3(4'f32, 0, -2)),
    normal: mat3(),
    opacity: 0.8,
    frames: 24,
    pivot: vec3(0.5, 0.5, 0),
    rect: vec4(0, 0, 320, 200),
    quantity: 1,
    temperature: 21.5,
    tags: @["ui", "nim"],
    recipients: @["ana@example.com"],
    lockedCount: 3,
    lockedOpacity: 0.5,
    lockedTags: @["locked"],
    uv: vec2(0.5, 0.5),
    grid: 2.5,
    volume: 0.7,
    progress: 35,
    warmth: 0.25,
    keywords: @["immediate mode"],
    lockedFill: 0.4,
    balance: -0.35,
    exposure: 1.2,
    pan: 40,
    brightness: 0.6
  )


proc initialNumbersExample(): NumbersExample =
  NumbersExample(
    window: WindowState(
      open: true,
      position: vec2(190, 240),
      size: vec2(720, 560)
    ),
    fieldsOpen: true,
    vectorsOpen: true,
    dragsOpen: true,
    fillsOpen: true,
    steppersOpen: true
  )


proc numbersWindow(ui: var Ui; state: var State) =
  ui.window(state.numbersExample.window, "Numbers and chips", [
    horizontalOverflow fit,
    verticalOverflow scroll
  ]):
    ui.collapsingHeader(state.numbersExample.fieldsOpen, "Number fields", [foldout]):
      ui.box([stack], [gap 16]):
        ui.numberFields(state.numbers)
        ui.expressionFields(state.numbers)

    ui.collapsingHeader(state.numbersExample.vectorsOpen, "Vectors and matrices", [foldout]):
      ui.box([stack], [gap 16]):
        ui.vectorFields(state.numbers)
        ui.matrixFields(state.numbers)

    ui.collapsingHeader(state.numbersExample.dragsOpen, "Drag to scrub", [foldout]):
      ui.dragFields(state.numbers)

    ui.collapsingHeader(state.numbersExample.fillsOpen, "Fill bars", [foldout]):
      ui.fillFields(state.numbers)

    ui.collapsingHeader(state.numbersExample.steppersOpen, "Steppers and chips", [foldout]):
      ui.box([stack], [gap 16]):
        ui.stepperFields(state.numbers)
        ui.chipFields(state.numbers)
        ui.lockedNumbers(state.numbers)


proc resetLayout(state: var State) =
  state.docking.layout = initialDocking().layout
  state.layout.window = initialLayoutExample().window
  state.widgetsExample.window = initialWidgetsExample().window
  state.textExample.window = initialTextExample().window
  state.textInputExample.window = initialTextInputExample().window
  state.interactionExample.window = initialInteractionExample().window
  state.overlaysExample.window = initialOverlaysExample().window
  state.listsExample.window = initialListsExample().window
  state.linesExample.window = initialLinesExample().window
  state.viewportExample.window = initialViewportExample().window
  state.numbersExample.window = initialNumbersExample().window


proc showcase(ui: var Ui; state: var State) =
  state.dynamicText.tick()

  ui.box([app]):
    ui.menuDemo(state)

    if state.menus.resetLayout:
      state.menus.resetLayout = false
      state.resetLayout()

    ui.box([page]):
      ui.box([group, header]):
        ui.text("👑 Impressive", [title])
        ui.text("Renderer and window agnostic styled UI library for Nim.", [subtitle])

      ui.dockSpace(state.docking.layout, [grow 1]):
        ui.layoutWindow(state)
        ui.widgetsWindow(state)
        ui.textWindow(state)
        ui.textInputWindow(state)
        ui.interactionWindow(state)
        ui.overlaysWindow(state)
        ui.listsWindow(state)
        ui.linesWindow(state)
        ui.viewportWindow(state.viewportExample)
        ui.numbersWindow(state)

    ui.renameDialog(state.rename)

if not init():
  quit "Failed to initialize GLFW"

windowHint(CONTEXT_VERSION_MAJOR, 3)
windowHint(CONTEXT_VERSION_MINOR, 3)
windowHint(OPENGL_PROFILE, OPENGL_CORE_PROFILE)
windowHint(OPENGL_FORWARD_COMPAT, TRUE)

let window = createWindow(1200, 720, "Impressive", nil, nil)
window.makeContextCurrent()
loadExtensions()

let renderer = newGlRenderer()
let atlas = newAtlas(
  [sans, mono, karla, proggy],
  images = [panel, ribbon, plusIcon, playIcon, ring],
  emoji = twemoji,
  maxSize = renderer.maxTextureSize
)


proc newLiveTarget(): tuple[framebuffer, texture: GLuint] =
  glGenTextures(1, addr result.texture)
  glBindTexture(GL_TEXTURE_2D, result.texture)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, liveSize, liveSize, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glGenFramebuffers(1, addr result.framebuffer)
  glBindFramebuffer(GL_FRAMEBUFFER, result.framebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, result.texture, 0)
  glBindFramebuffer(GL_FRAMEBUFFER, 0)


proc clearRect(x, y, size: int; red, green, blue: float32) =
  glScissor(x.GLint, y.GLint, size.GLsizei, size.GLsizei)
  glClearColor(red, green, blue, 1)
  glClear(GL_COLOR_BUFFER_BIT)


proc renderLive(framebuffer: GLuint; time: float) =
  let wave = (sin(time) * 0.5 + 0.5).float32
  let travel = int((sin(time * 1.3) * 0.5 + 0.5) * float(liveSize - 64))
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glViewport(0, 0, liveSize, liveSize)
  glEnable(GL_SCISSOR_TEST)
  clearRect(0, 0, liveSize, 0.10, 0.12 + 0.2 * wave, 0.30)
  clearRect(travel, travel, 64, 1.0, 0.8, 0.3)
  clearRect(liveSize - 64 - travel, travel, 64, 0.3, 0.6, 1.0)
  clearRect(0, liveSize - 24, 24, 0.9, 0.2, 0.2)
  glDisable(GL_SCISSOR_TEST)
  glBindFramebuffer(GL_FRAMEBUFFER, 0)


let liveTarget = newLiveTarget()
var backdrop = newWaves()
var lastFrame = getTime()
var scenery = newCubeScene()
atlas.attach(liveView, liveTarget.texture.uint64)
atlas.attach(sceneView, scenery.color.uint64)
atlas.attach(sceneDepth, scenery.depth.uint64)
var ui = newImpressive(atlas, theme)
ui.clipboard = window.clipboard
ui.systemDrag = window.systemDrag
var state = State(
  volume: 0.5,
  widgets: Widgets(
    atlas: atlas,
    volume: 0.5,
    gain: 0.3,
    steps: 4,
    levels: [0.2, 0.6, 0.9],
    quality: standard,
    seek: 0.4,
    accent: color(0.30, 0.60, 1.00, 1),
    tint: color(1, 0.5, 0.2, 0.8)
  ),
  textInputs: initialTextInputs(),
  docking: initialDocking(),
  layout: initialLayoutExample(),
  widgetsExample: initialWidgetsExample(),
  textExample: initialTextExample(),
  textInputExample: initialTextInputExample(),
  interactionExample: initialInteractionExample(),
  overlaysExample: initialOverlaysExample(),
  listsExample: initialListsExample(),
  linesExample: initialLinesExample(),
  viewportExample: initialViewportExample(),
  numbers: initialNumbers(),
  numbersExample: initialNumbersExample(),
  rename: Rename(name: "Untitled", dialog: WindowState(open: false)),
  selections: Selections(
    nodes: Selection[string](multiple: true),
    locked: newSeq[bool](sceneNodes.len),
    playing: -1
  ),
  links: Links(
    website: "https://nim-lang.org",
    message: "Thanks! The demo is at https://github.com/RowDaBoat/impressive/tree/main/examples (draft), see you there."
  )
)


proc renderScene(example: var ViewportExample; scale: float32) =
  let size = ivec2(ceil(example.size * scale))
  example.updateCamera()
  scenery.render(size, example.view, example.projection, example.cube)


proc drawFrame() =
  let time = getTime()
  let delta = float32(time - lastFrame)
  lastFrame = time
  renderLive(liveTarget.framebuffer, time)
  state.viewportExample.renderScene(window.scale)
  ui.persistLayout(layoutPath, state.docking.layout)
  let drawList = ui.frame(window.events, window.size, window.scale):
    ui.showcase(state)

  window.setCursor(ui.mouseCursor)

  if state.menus.quit:
    window.setWindowShouldClose(true)

  var cursorX, cursorY: cdouble
  window.getCursorPos(addr cursorX, addr cursorY)
  let size = window.size
  let target = vec2(cursorX.float32 / size.x * 2 - 1, 1 - cursorY.float32 / size.y * 2)
  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  backdrop.draw(window.framebufferSize, time.float32, delta, target)
  renderer.draw(drawList, window.framebufferSize)
  window.swapBuffers()


proc onRefresh(window: Window) {.cdecl.} =
  drawFrame()


discard window.setWindowRefreshCallback(onRefresh)

while not window.windowShouldClose():
  drawFrame()
  waitEventsTimeout(0.001)

window.destroyWindow()
terminate()


{.pop.}
