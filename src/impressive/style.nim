import chroma

type
  Radii* = object
    topLeft*, topRight*, bottomRight*, bottomLeft*: float32

  PropertyKind* {.pure.} = enum
    background, width, height, radius, hover, active, focus, disabled

  Property* = object
    case kind*: PropertyKind
    of PropertyKind.background:
      color*: Color
    of PropertyKind.width, PropertyKind.height:
      length*: float32
    of PropertyKind.radius:
      radii*: Radii
    of PropertyKind.hover, PropertyKind.active, PropertyKind.focus, PropertyKind.disabled:
      properties*: seq[Property]

  ComputedStyle* = object
    background*: Color = color(1, 1, 1, 1)
    width*, height*: float32
    radius*: Radii

proc background*(color: Color): Property =
  Property(kind: PropertyKind.background, color: color)

proc width*(length: float32): Property =
  Property(kind: PropertyKind.width, length: length)

proc height*(length: float32): Property =
  Property(kind: PropertyKind.height, length: length)

proc radius*(all: float32): Property =
  Property(kind: PropertyKind.radius, radii: Radii(topLeft: all, topRight: all, bottomRight: all, bottomLeft: all))

proc radius*(topLeft, topRight, bottomRight, bottomLeft: float32): Property =
  Property(kind: PropertyKind.radius, radii: Radii(topLeft: topLeft, topRight: topRight, bottomRight: bottomRight, bottomLeft: bottomLeft))

proc hover*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.hover, properties: @properties)

proc active*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.active, properties: @properties)

proc focus*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.focus, properties: @properties)

proc disabled*(properties: openArray[Property]): Property =
  Property(kind: PropertyKind.disabled, properties: @properties)

proc apply(computed: var ComputedStyle; properties: openArray[Property]) =
  for property in properties:
    case property.kind
    of PropertyKind.background: computed.background = property.color
    of PropertyKind.width: computed.width = property.length
    of PropertyKind.height: computed.height = property.length
    of PropertyKind.radius: computed.radius = property.radii
    of PropertyKind.hover, PropertyKind.active, PropertyKind.focus, PropertyKind.disabled: discard

proc applyState(computed: var ComputedStyle; properties: openArray[Property]; kind: PropertyKind) =
  for property in properties:
    if property.kind == kind:
      computed.apply(property.properties)

proc compute*(properties: openArray[Property]; hovered, pressed = false): ComputedStyle =
  result = ComputedStyle()
  result.apply(properties)
  if hovered:
    result.applyState(properties, PropertyKind.hover)
  if pressed:
    result.applyState(properties, PropertyKind.active)
