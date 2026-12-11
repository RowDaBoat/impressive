import std/os
import std/strutils
import nglfw
import opengl
import impressive
import impressive/renderers/gl
import impressive/platforms/glfw

const
  sans = font(staticRead("fonts/Roboto-Medium.ttf"), 16, 32)
  mono = font(staticRead("fonts/Cousine-Regular.ttf"), 16)
  karla = font(staticRead("fonts/Karla-Regular.ttf"), 24)
  proggy = font(staticRead("fonts/ProggyClean.ttf"), 13)
  twemoji = font(staticRead("fonts/TwemojiMozilla.ttf"))

proc systemFonts(path: string): seq[Font] =
  if fileExists(path):
    result.add font(readFile(path))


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
  panel = image(24, 24, framePixels(24, 6))
  ribbon = image(48, 16, ribbonPixels(48, 16, 20))

const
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
  viewport = class("viewport")
  item = class("item")
  paragraph = class("paragraph")
  narrow = class("narrow")
  sliced = class("sliced")
  tiled = class("tiled")
  banner = class("banner")
  tabs = class("tabs")
  tabButton = class("tabButton")
  selected = class("selected")
  clipFrame = class("clipFrame")
  combo = class("combo")
  comboList = class("comboList")
  option = class("option")
  tip = class("tip")
  help = class("help")
  pad = class("pad")

let
  pageColor = color(0.07, 0.07, 0.09)
  panelColor = color(0.12, 0.12, 0.15)
  edgeColor = color(0.22, 0.22, 0.28)
  trackColor = color(0.18, 0.18, 0.23)
  accentColor = color(0.30, 0.60, 1.00)
  accentHover = color(0.45, 0.70, 1.00)
  accentPressed = color(0.20, 0.45, 0.85)
  dangerColor = color(0.85, 0.30, 0.30)
  mutedColor = color(0.60, 0.60, 0.68)
  white = color(1, 1, 1)

let theme = newTheme([
  rule(page, [
    grow 1,
    direction column,
    gap 16,
    padding 20,
    background pageColor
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
  rule(viewport > viewport, [
    width 110,
    height 60,
    margin(0, 20),
    background edgeColor,
    overflow Overflow.hidden
  ]),
  rule(paragraph, [
    font sans,
    fontSize 14,
    textColor mutedColor
  ]),
  rule(narrow, [
    width 180,
    direction column,
    padding 8,
    background trackColor,
    radius 6,
    overflow Overflow.hidden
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
    overflow Overflow.hidden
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
  rule(tip, [
    layer 1,
    padding(4, 8),
    radius 4,
    background edgeColor
  ]),

  rule(buttonClass, [
    padding(10, 18),
    radius 8,
    font sans,
    fontSize 16,
    textColor white
  ]),
  rule(buttonClass and combo, [
    width 160,
    padding(8, 12),
    radius 6,
    fontSize 14,
    background panelColor,
    border 1,
    borderColor edgeColor,
    hover [
      borderColor accentColor
    ],
    disabled [
      textColor mutedColor,
      background trackColor
    ]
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
      background accentPressed,
      font mono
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
  rule(tabs, [
    gap 4,
    padding 4,
    radius 10,
    background panelColor,
    border 1,
    borderColor edgeColor
  ]),
  rule(buttonClass and tabButton, [
    padding(8, 14),
    radius 6,
    fontSize 14,
    textColor mutedColor,
    hover [
      background trackColor,
      textColor white
    ]
  ]),
  rule(buttonClass and tabButton and selected, [
    background accentColor,
    textColor white,
    hover [
      background accentHover
    ]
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
])

type
  Tab = enum
    fontsTab = "Fonts"
    boxesTab = "Boxes"
    justifyTab = "Justify"
    alignTab = "Align"
    growTab = "Grow and gap"
    buttonsTab = "Buttons"
    overflowTab = "Overflow"
    textTab = "Text"
    slicesTab = "9-slices"
    linesTab = "Lines"
    overlaysTab = "Overlays"
    disabledTab = "Disabled"
    unicodeTab = "Unicode"
    interactionTab = "Interaction"

  Choice = object
    selected: int
    open: bool

  Interaction = object
    downs: array[MouseButton, int]
    ups: array[MouseButton, int]
    clicks: array[MouseButton, int]
    passedClicks: int
    blockedClicks: int
    carrying: bool
    drops: int
    scrolled: float32
    menuOpen: bool
    choice: string

  State = object
    clicks: int
    resets: int
    tab: Tab
    top: Choice
    bottom: Choice
    locked: bool
    lockedChoice: Choice
    interaction: Interaction

const fruits = ["Apple", "Banana", "Cherry", "Grape", "Pear"]

template section(ui: var Ui; name: string; body: untyped) =
  ui.box([card]):
    ui.text(name, [cardTitle])
    body

proc fonts(ui: var Ui) =
  ui.section("Fonts"):
    ui.text("Roboto Medium, baked at 16 and 32", [
      font sans,
      fontSize 16
    ])
    ui.text("Cousine Regular, monospace", [
      font mono,
      fontSize 16
    ])
    ui.text("Karla Regular, baked at 24", [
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
      ui.text("from 16 and 32", [caption])

proc boxes(ui: var Ui) =
  ui.section("Boxes"):
    ui.box([group], [gap 12]):
      ui.box("square", [swatch]): discard
      ui.box("radius", [swatch], [radius 14]): discard
      ui.box("corners", [swatch], [radius(0, 20, 0, 20)]): discard
      ui.box("border", [swatch, outline]): discard
      ui.box("both", [swatch, filled]): discard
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
    ui.box([group], [gap 10]):
      for value in [Align.start, Align.center, Align.finish, Align.stretch]:
        let size = if value == Align.stretch: 0'f32 else: 1'f32
        ui.box([stack], [grow 1]):
          ui.text($value, [label])
          ui.box([track], [
            height 80,
            gap 6,
            padding 6,
            align value
          ]):
            for height in [20'f32, 44, 30]:
              ui.box([chip], [
                width 18,
                height height * size
              ]): discard
            ui.box([marker]): discard

proc growDemo(ui: var Ui) =
  ui.section("Grow and gap"):
    ui.box([group], [
      gap 6,
      height 32
    ]):
      ui.box("fixed 70", [swatch], [
        width 70,
        height 0,
        background edgeColor,
        radius 6
      ]): discard
      ui.box("grow 1", [swatch], [
        width 0,
        height 0,
        grow 1,
        radius 6
      ]): discard
      ui.box("grow 2", [swatch], [
        width 0,
        height 0,
        grow 2,
        background accentColor,
        radius 6
      ]): discard
    ui.box([stack]):
      for inset in [0'f32, 40, 80]:
        ui.box([bar], [margin(0, inset)]): discard

proc overflowDemo(ui: var Ui; state: var State) =
  ui.section("Overflow"):
    ui.box([group], [gap 12]):
      for value in Overflow:
        ui.box([stack]):
          ui.text($value, [label])
          ui.box([viewport], [overflow value]):
            for index in 1 .. 4:
              ui.box("item " & $index, [item]): discard
      ui.box([stack]):
        ui.text("nested", [label])
        ui.box([viewport], [overflow Overflow.hidden]):
          ui.box([viewport]):
            for index in 1 .. 3:
              ui.box("nested " & $index, [item]): discard
          if ui.button("half hidden", [primary]).clicked:
            inc state.clicks

const lorem = "Impressive wraps text at word boundaries, breaks words longer than the line, and clamps to a number of lines with an ellipsis."

proc textDemo(ui: var Ui) =
  ui.section("Text"):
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

proc sliceDemo(ui: var Ui) =
  ui.section("9-slices"):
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
      ui.box([stack]):
        ui.text("tint", [label])
        ui.box("tinted", [sliced], [backgroundImage(panel, slices(7), tint = dangerColor)]): discard
      ui.box([stack]):
        ui.text("smaller than slices", [label], [width 150])
        ui.box([sliced], [
          width 10,
          height 10,
          padding 0
        ]): discard
      ui.box([stack]):
        ui.text("radius", [label])
        ui.box("rounded", [sliced], [radius 16]): discard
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

proc lineDemo(ui: var Ui; state: var State) =
  ui.section("Lines"):
    ui.box([canvas]):
      let source = ui.box("Source", [node]): discard
      let target = ui.box("Target", [node], [alignSelf Align.finish]): discard

      ui.line([knot(right(source)), knot(left(target))], [dotted])

      let link = ui.line([
        knot(right(source), after = right(source, vec2(80, 0))),
        knot(left(target), before = left(target, vec2(-80, 0)))
      ], [wire])

      if link.clicked:
        inc state.clicks

      ui.line([
        knot(anchor(source, vec2(0.5, 0))),
        knot(anchor(source, vec2(0.5, 0), vec2(0, -40))),
        knot(anchor(target, vec2(0.5, 0), vec2(0, -40))),
        knot(anchor(target, vec2(0.5, 0)))
      ], [dashed])

      ui.line([
        knot(bottom(source), after = bottom(source, vec2(0, 120))),
        knot(bottom(target), before = bottom(target, vec2(0, 60)))
      ], [pill])

    ui.text("wire clicked " & $state.clicks & " times", [label], [width 240])


proc dropdown(ui: var Ui; choice: var Choice) =
  let picker = ui.button(fruits[choice.selected], [combo])

  if picker.clicked:
    choice.open = not choice.open

  if not choice.open:
    return

  let list = ui.overlay(below(picker, vec2(0, 4)), [comboList]):
    for index, fruit in fruits:
      ui.keyed(index):
        if ui.button(fruit, [option]).clicked:
          choice.selected = index
          choice.open = false

  if list.dismissed:
    choice.open = false


proc overlayDemo(ui: var Ui; state: var State) =
  ui.section("Overlays"):
    ui.box([group], [align Align.center]):
      ui.box([clipFrame]):
        ui.keyed("top"):
          ui.dropdown(state.top)

      ui.text("inside overflow hidden", [caption])
      let helpButton = ui.button("?", [help])

      if helpButton.hovered:
        ui.overlay(rightOf(helpButton, vec2(8, 0)), [tip]):
          ui.text("overlays draw above everything", [caption], [textColor white])

    if ui.button("Clicked " & $state.clicks & " times", [primary]).clicked:
      inc state.clicks

    ui.box([], [height 300]): discard

    ui.box([group], [align Align.center]):
      ui.keyed("bottom"):
        ui.dropdown(state.bottom)

      ui.text("flips above near the window edge", [caption])


proc lockLabel(state: State): string =
  if state.locked:
    return "Enable"

  "Disable"


proc disabledDemo(ui: var Ui; state: var State) =
  ui.section("Disabled"):
    if ui.button(state.lockLabel, [primary]).clicked:
      state.locked = not state.locked

    ui.box([group], [
      align Align.center,
      disabled state.locked
    ]):
      if ui.button("Clicked " & $state.clicks & " times", [primary]).clicked:
        inc state.clicks

      if ui.button("Reset", [danger], [disabled state.clicks == 0]).clicked:
        state.clicks = 0

      ui.keyed("locked"):
        ui.dropdown(state.lockedChoice)

    ui.box([canvas], [
      height 160,
      padding 16,
      disabled state.locked
    ]):
      let source = ui.box("Source", [node]): discard
      let target = ui.box("Target", [node]): discard

      let link = ui.line([
        knot(right(source), after = right(source, vec2(60, 0))),
        knot(left(target), before = left(target, vec2(-60, 0)))
      ], [wire])

      if link.clicked:
        inc state.clicks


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


proc unicodeDemo(ui: var Ui) =
  ui.box([], [
    gap 16,
    align Align.start
  ]):
    ui.box([stack], [
      gap 16,
      grow 1
    ]):
      ui.scripts()
      ui.hanForms()

    ui.box([stack], [
      gap 16,
      grow 1
    ]):
      ui.emoji()
      ui.mixedText()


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


proc scrollDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Scroll"):
    let area = ui.box([pad]):
      ui.text("scroll here: " & formatFloat(interaction.scrolled, ffDecimal, 1), [caption])
      ui.button("buttons take the scroll", [option])

    interaction.scrolled += area.scroll.y


proc contextMenu(ui: var Ui; area: Handle; interaction: var Interaction) =
  if area.clicked(right):
    interaction.menuOpen = true

  if not interaction.menuOpen:
    return

  let menu = ui.overlay(below(area, vec2(0, 4)), [comboList]):
    for item in ["Copy", "Paste", "Delete"]:
      ui.keyed(item):
        if ui.button(item, [option]).clicked:
          interaction.choice = item
          interaction.menuOpen = false

  if menu.dismissed(left) or menu.dismissed(right):
    interaction.menuOpen = false


proc contextMenuDemo(ui: var Ui; interaction: var Interaction) =
  ui.section("Context menu"):
    let area = ui.box([pad]):
      ui.text("right click for a menu", [caption])
      ui.text("chose: " & interaction.choice, [caption])

    ui.contextMenu(area, interaction)


proc interactionDemo(ui: var Ui; state: var State) =
  ui.box([], [
    gap 16,
    align Align.start
  ]):
    ui.box([stack], [
      gap 16,
      grow 1
    ]):
      ui.mouseButtonsDemo(state.interaction)
      ui.clickThroughDemo(state.interaction)

    ui.box([stack], [
      gap 16,
      grow 1
    ]):
      ui.dropDemo(state.interaction)
      ui.scrollDemo(state.interaction)
      ui.contextMenuDemo(state.interaction)


proc tabClasses(tab: Tab; state: State): seq[Class] =
  result = @[tabButton]

  if tab == state.tab:
    result.add selected


proc tabBar(ui: var Ui; state: var State) =
  ui.box([tabs]):
    for tab in Tab:
      ui.keyed(tab):
        let classes = tabClasses(tab, state)

        if ui.button($tab, classes).clicked:
          state.tab = tab


proc tabContent(ui: var Ui; state: var State) =
  case state.tab
  of fontsTab: ui.fonts()
  of boxesTab: ui.boxes()
  of justifyTab: ui.justifyDemo()
  of alignTab: ui.alignDemo()
  of growTab: ui.growDemo()
  of buttonsTab: ui.buttons(state)
  of overflowTab: ui.overflowDemo(state)
  of textTab: ui.textDemo()
  of slicesTab: ui.sliceDemo()
  of linesTab: ui.lineDemo(state)
  of overlaysTab: ui.overlayDemo(state)
  of disabledTab: ui.disabledDemo(state)
  of unicodeTab: ui.unicodeDemo()
  of interactionTab: ui.interactionDemo(state)


proc showcase(ui: var Ui; state: var State) =
  ui.box([page]):
    ui.box([group, header]):
      ui.text("Impressive", [title])
      ui.text("everything here is a box, styled by rules", [subtitle])

    ui.tabBar(state)

    ui.box([group]):
      ui.tabContent(state)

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
  images = [panel, ribbon],
  fallbacks = systemFonts("/System/Library/Fonts/Supplemental/Arial Unicode.ttf"),
  emoji = twemoji,
  languages = {
    "ja": systemFonts("/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc"),
    "zh": systemFonts("/System/Library/Fonts/Hiragino Sans GB.ttc"),
    "ko": systemFonts("/System/Library/Fonts/AppleSDGothicNeo.ttc")
  },
  maxSize = renderer.maxTextureSize
)
var ui = newImpressive(atlas, theme)
var state = State()

while not window.windowShouldClose():
  let drawList = ui.frame(window.events, window.size, window.scale):
    ui.showcase(state)

  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  renderer.draw(drawList, window.framebufferSize)
  window.swapBuffers()
  pollEvents()

window.destroyWindow()
terminate()
