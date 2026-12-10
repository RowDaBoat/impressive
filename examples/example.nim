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
  danger = class("danger")
  viewport = class("viewport")
  item = class("item")
  paragraph = class("paragraph")
  narrow = class("narrow")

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
  rule(page, [grow 1, direction column, gap 16, padding 20, background pageColor]),
  rule(header, [align Align.finish, gap 12]),
  rule(title, [font sans, fontSize 32]),
  rule(subtitle, [font karla, fontSize 18, textColor mutedColor]),
  rule(group, [gap 16]),
  rule(stack, [direction column, gap 4]),

  rule(card, [grow 1, direction column, gap 10, padding 14, radius 10, background panelColor, border 1, borderColor edgeColor]),
  rule(card > cardTitle, [font sans, fontSize 14, textColor mutedColor]),
  rule(label, [font mono, fontSize 12, textColor mutedColor, width 110]),
  rule(caption, [font mono, fontSize 12, textColor mutedColor]),
  rule(sample, [textColor accentColor, font sans]),

  rule(swatch, [width 80, height 56, background trackColor, justify Justify.center, align Align.center, fontSize 12]),
  rule(swatch and outline, [background color(0, 0, 0, 0), border 2, borderColor accentColor, radius 10]),
  rule(swatch and filled, [background dangerColor, border 3, borderColor white, radius 28]),
  rule(nest, [padding 8, radius 6, background trackColor]),
  rule(nest > nest, [margin 8, background edgeColor]),

  rule(track, [height 28, gap 4, padding(0, 4), align Align.center, background trackColor, radius 6]),
  rule(track > chip, [width 20, height 20, radius 4, background accentColor]),
  rule(track > marker, [width 18, radius 4, background dangerColor, height 20, alignSelf Align.center]),
  rule(bar, [height 10, radius 3, background trackColor]),
  rule(viewport, [width 150, height 96, direction column, gap 6, padding 6, background trackColor, radius 6, border 1, borderColor edgeColor]),
  rule(viewport > viewport, [width 110, height 60, margin(0, 20), background edgeColor, overflow Overflow.hidden]),
  rule(paragraph, [font sans, fontSize 14, textColor mutedColor]),
  rule(narrow, [width 180, direction column, padding 8, background trackColor, radius 6, overflow Overflow.hidden]),
  rule(item, [width 190, height 24, padding(0, 8), align Align.center, radius 4, background accentColor, fontSize 12]),

  rule(buttonClass, [padding(10, 18), radius 8, font sans, fontSize 16, textColor white]),
  rule(buttonClass and primary, [width 180, height 44, background accentColor, hover [background accentHover], active [background accentPressed, font mono]]),
  rule(buttonClass and danger, [border 2, borderColor dangerColor, textColor dangerColor, hover [background dangerColor, textColor white]]),
])

type State = object
  clicks: int
  resets: int

template section(ui: var Ui; name: string; body: untyped) =
  ui.box([card]):
    ui.text(name, [cardTitle])
    body

proc fonts(ui: var Ui) =
  ui.section("Fonts"):
    ui.text("Roboto Medium, baked at 16 and 32", [font sans, fontSize 16])
    ui.text("Cousine Regular, monospace", [font mono, fontSize 16])
    ui.text("Karla Regular, baked at 24", [font karla, fontSize 24])
    ui.text("ProggyClean, pixel font at 13", [font proggy, fontSize 13])
    ui.box([group], [gap 12, align Align.finish]):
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
      ui.box([track], [width 220, height 42, padding 6, gap 8]):
        ui.box("shrink 1", [swatch], [width 150, height 30, shrink 1, background accentColor, radius 6]): discard
        ui.box("shrink 1", [swatch], [width 150, height 30, shrink 1, background accentColor, radius 6]): discard

proc justifyDemo(ui: var Ui) =
  ui.section("Justify"):
    for value in Justify:
      ui.box([group], [gap 8, align Align.center]):
        ui.text($value, [label])
        ui.box([track], [grow 1, justify value]):
          for _ in 0 ..< 3:
            ui.box([chip]): discard

proc alignDemo(ui: var Ui) =
  ui.section("Align"):
    ui.box([group], [gap 10]):
      for value in [Align.start, Align.center, Align.finish, Align.stretch]:
        let size = if value == Align.stretch: 0'f32 else: 1'f32
        ui.box([stack], [grow 1]):
          ui.text($value, [label])
          ui.box([track], [height 80, gap 6, padding 6, align value]):
            for height in [20'f32, 44, 30]:
              ui.box([chip], [width 18, height height * size]): discard
            ui.box([marker]): discard

proc growDemo(ui: var Ui) =
  ui.section("Grow and gap"):
    ui.box([group], [gap 6, height 32]):
      ui.box("fixed 70", [swatch], [width 70, height 0, background edgeColor, radius 6]): discard
      ui.box("grow 1", [swatch], [width 0, height 0, grow 1, radius 6]): discard
      ui.box("grow 2", [swatch], [width 0, height 0, grow 2, background accentColor, radius 6]): discard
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
    ui.box([group], [gap 12, align Align.start]):
      ui.box([stack]):
        ui.text("wrap", [label])
        ui.box([narrow]):
          ui.text(lorem, [paragraph], [wrap true])
      ui.box([stack]):
        ui.text("maxLines 2", [label])
        ui.box([narrow]):
          ui.text(lorem, [paragraph], [wrap true, maxLines 2])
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
        ui.box([group], [width 260, gap 8, align Align.start]):
          ui.box([chip], [width 20, height 20, radius 4, background accentColor]): discard
          ui.text(lorem, [paragraph], [wrap true, shrink 1])

proc buttons(ui: var Ui; state: var State) =
  ui.section("Buttons"):
    ui.box([group], [gap 12, align Align.center]):
      if ui.button("Clicked " & $state.clicks & " times", [primary]).clicked:
        inc state.clicks
      if ui.button("Reset", [danger]).clicked:
        state.clicks = 0
        inc state.resets
      ui.text("resets: " & $state.resets, [caption])

proc showcase(ui: var Ui; state: var State) =
  ui.box([page]):
    ui.box([group, header]):
      ui.text("Impressive", [title])
      ui.text("everything here is a box, styled by rules", [subtitle])
    ui.box([group]):
      ui.fonts()
      ui.boxes()
    ui.box([group]):
      ui.justifyDemo()
      ui.alignDemo()
    ui.box([group]):
      ui.growDemo()
      ui.buttons(state)
    ui.box([group]):
      ui.overflowDemo(state)
    ui.box([group]):
      ui.textDemo()

if not init():
  quit "Failed to initialize GLFW"

windowHint(CONTEXT_VERSION_MAJOR, 3)
windowHint(CONTEXT_VERSION_MINOR, 3)
windowHint(OPENGL_PROFILE, OPENGL_CORE_PROFILE)
windowHint(OPENGL_FORWARD_COMPAT, TRUE)

let window = createWindow(1200, 1240, "Impressive", nil, nil)
window.makeContextCurrent()
loadExtensions()

var ui = newImpressive(newAtlas([sans, mono, karla, proggy]), theme)
let renderer = newGlRenderer()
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
