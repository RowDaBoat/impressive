import std/algorithm
import style

type
  Selector* = object
    classes*: seq[Class]
    parent*: seq[Class]

  Rule* = object
    selector*: Selector
    properties*: seq[Property]

  Theme* = ref object
    rules: seq[Rule]

  Entry = object
    specificity: int
    order: int
    rule: int
    state: PropertyKind
    base: bool

proc selector*(class: Class): Selector =
  Selector(classes: @[class])

proc `and`*(a, b: Class): Selector =
  Selector(classes: @[a, b])

proc `and`*(a: Selector; b: Class): Selector =
  result = a
  result.classes.add b

proc `>`*(parent, child: Selector): Selector =
  Selector(classes: child.classes, parent: parent.classes)

proc `>`*(parent: Class; child: Class): Selector =
  Selector(classes: @[child], parent: @[parent])

proc `>`*(parent: Selector; child: Class): Selector =
  Selector(classes: @[child], parent: parent.classes)

proc `>`*(parent: Class; child: Selector): Selector =
  Selector(classes: child.classes, parent: @[parent])

proc rule*(selector: Selector; properties: openArray[Property]): Rule =
  Rule(selector: selector, properties: @properties)

proc rule*(class: Class; properties: openArray[Property]): Rule =
  rule(selector(class), properties)

proc newTheme*(rules: openArray[Rule]): Theme =
  Theme(rules: @rules)

let builtinRules = [
  rule(buttonClass, [justify Justify.center, align Align.center]),
  rule(textClass, [clickThrough true]),
]

proc specificity(selector: Selector): int =
  selector.classes.len + selector.parent.len

proc containsAll(classes, required: openArray[Class]): bool =
  for class in required:
    if class notin classes:
      return false
  true

proc matches(selector: Selector; classes, parentClasses: openArray[Class]): bool =
  selector.classes.len > 0 and classes.containsAll(selector.classes) and parentClasses.containsAll(selector.parent)

proc hasState(properties: openArray[Property]; state: PropertyKind): bool =
  for property in properties:
    if property.kind == state:
      return true

proc compute*(
  theme: Theme;
  classes, parentClasses: openArray[Class];
  inline: openArray[Property];
  hovered = false;
  pressed = false;
  disabled = false
): ComputedStyle =
  result = ComputedStyle()
  for rule in builtinRules:
    if rule.selector.matches(classes, parentClasses):
      result.apply(rule.properties)
  if not theme.isNil:
    var entries: seq[Entry]
    for index, rule in theme.rules:
      if not rule.selector.matches(classes, parentClasses):
        continue
      let specificity = rule.selector.specificity
      entries.add Entry(specificity: specificity, order: entries.len, rule: index, base: true)
      if hovered and rule.properties.hasState(PropertyKind.hover):
        entries.add Entry(specificity: specificity + 1, order: entries.len, rule: index, state: PropertyKind.hover)
      if pressed and rule.properties.hasState(PropertyKind.active):
        entries.add Entry(specificity: specificity + 1, order: entries.len, rule: index, state: PropertyKind.active)
      if disabled and rule.properties.hasState(PropertyKind.disabled):
        entries.add Entry(specificity: specificity + 1, order: entries.len, rule: index, state: PropertyKind.disabled)
    entries.sort(proc (a, b: Entry): int = cmp((a.specificity, a.order), (b.specificity, b.order)))
    for entry in entries:
      let properties = theme.rules[entry.rule].properties
      if entry.base:
        result.apply(properties)
      else:
        result.applyState(properties, entry.state)
  result.apply(inline)
  if hovered:
    result.applyState(inline, PropertyKind.hover)
  if pressed:
    result.applyState(inline, PropertyKind.active)
  if disabled:
    result.applyState(inline, PropertyKind.disabled)
