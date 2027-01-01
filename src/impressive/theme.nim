{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
import std/hashes
import std/tables
import chroma
import style
import icons

type
  Ancestor* = object
    classes*: seq[Class]
    states*: set[PropertyKind]

  Selector* = object
    classes*: seq[Class]
    parent*: seq[Class]
    states*: set[PropertyKind]
    parentStates*: set[PropertyKind]
    ancestors*: seq[Ancestor]

  Rule* = object
    selector*: Selector
    properties*: seq[Property]

  RuleIndex = object
    byClass: Table[Class, seq[int]]
    nested: seq[Class]
    states: seq[set[PropertyKind]]
    found: seq[int]

  StyleKey = object
    classes: seq[Class]
    parentClasses: seq[Class]
    states: set[PropertyKind]
    parentStates: set[PropertyKind]
    ancestors: seq[Ancestor]

  CachedStyle = object
    key: StyleKey
    style: ComputedStyle

  Theme* = ref object
    rules: seq[Rule]
    index: RuleIndex
    entries: seq[Entry]
    styles: Table[Hash, CachedStyle]

  Entry = object
    specificity: int
    order: int
    rule: int
    state: PropertyKind
    base: bool


converter toSelector*(class: Class): Selector =
  Selector(classes: @[class])


proc toSelector(selector: Selector): Selector =
  selector


proc mergeAncestors(left, right: seq[Ancestor]): seq[Ancestor] =
  result = left

  for level, ancestor in right:
    if level < result.len:
      result[level].classes.add ancestor.classes
      result[level].states.incl ancestor.states
    else:
      result.add ancestor


proc `and`*[A, B: Class | Selector](a: A; b: B): Selector =
  let left = a.toSelector
  let right = b.toSelector
  Selector(
    classes: left.classes & right.classes,
    parent: left.parent & right.parent,
    states: left.states + right.states,
    parentStates: left.parentStates + right.parentStates,
    ancestors: mergeAncestors(left.ancestors, right.ancestors)
  )


proc lineage(selector: Selector): seq[Ancestor] =
  if selector.parent.len == 0:
    return @[]

  @[Ancestor(classes: selector.parent, states: selector.parentStates)] & selector.ancestors


proc `>`*[A, B: Class | Selector](parent: A; child: B): Selector =
  let outer = parent.toSelector
  let inner = child.toSelector
  let lineage = inner.lineage & Ancestor(classes: outer.classes, states: outer.states) & outer.lineage
  Selector(
    classes: inner.classes,
    parent: lineage[0].classes,
    states: inner.states,
    parentStates: lineage[0].states,
    ancestors: lineage[1 .. ^1]
  )


proc withState[T: Class | Selector](selector: T; state: PropertyKind): Selector =
  result = selector.toSelector
  result.states.incl state


proc hover*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.hover)


proc active*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.active)


proc disabled*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.disabled)


proc checked*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.checked)


proc front*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.front)


proc selected*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.selected)


proc focus*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.focus)


proc dragged*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.dragged)


proc dropTarget*[T: Class | Selector](selector: T): Selector =
  selector.withState(PropertyKind.dropTarget)


proc rule*(selector: Selector; properties: openArray[Property]): Rule =
  Rule(selector: selector, properties: @properties)


proc stateKinds(properties: openArray[Property]): set[PropertyKind] =
  for property in properties:
    result.incl property.kind


proc indexOf(rules: openArray[Rule]): RuleIndex =
  for index, rule in rules:
    result.states.add rule.properties.stateKinds

    if rule.selector.classes.len > 0:
      result.byClass.mgetOrPut(rule.selector.classes[0], @[]).add index

    if rule.selector.classes.len > 0 and rule.selector.ancestors.len > 0:
      result.nested.add rule.selector.classes[0]


proc newTheme*(rules: openArray[Rule]): Theme =
  Theme(rules: @rules, index: indexOf(rules))


const
  focusRingColor = color(0.35, 0.6, 1, 1)
  linkColor = color(0.45, 0.68, 1, 1)
  linkHoverColor = color(0.65, 0.82, 1, 1)
  linkActiveColor = color(0.35, 0.55, 0.9, 1)
  selectedColor = color(0.35, 0.6, 1, 0.35)
  fillColor = color(0.35, 0.6, 1, 0.35)
  xAxisColor = color(1, 0, 0, 1)
  yAxisColor = color(0, 1, 0, 1)
  zAxisColor = color(0, 0, 1, 1)
  wAxisColor = color(1, 1, 1, 1)
  outerRingClasses = [
    buttonClass,
    checkboxClass,
    radioClass,
    sliderClass,
    dropdownClass,
    collapsingBarClass,
    colorButtonClass,
    linkClass
  ]
  innerRingClasses = [tabClass, dropdownOptionClass, selectableClass]
  selectionClasses = [menuTitleClass, menuItemClass]
  focusTrapClasses = [modalClass, popupClass, menuListClass, dropdownListClass]


proc ringRule(class: Class; offset: float32): seq[Rule] =
  @[
    rule(class, [
      focusable true
    ]),
    rule(focus(class), [
      outline 2,
      outlineOffset offset,
      outlineColor focusRingColor
    ])
  ]


proc selectionRules(class: Class): seq[Rule] =
  @[
    rule(class, [
      focusable true
    ]),
    rule(focus(class), [
      background focusRingColor
    ]),
    rule(front(class), [
      background focusRingColor
    ])
  ]


proc focusRules(): seq[Rule] =
  for class in outerRingClasses:
    result.add ringRule(class, 1)

  for class in innerRingClasses:
    result.add ringRule(class, -2)

  for class in selectionClasses:
    result.add selectionRules(class)

  for class in [textInputClass, textAreaClass, dragInputClass]:
    result.add rule(class, [
      focusable true
    ])

  for class in focusTrapClasses:
    result.add rule(class, [
      trapFocus true
    ])


let builtinRules = @[
  rule(buttonClass, [
    justify Justify.center,
    align Align.center
  ]),
  rule(textClass, [
    clickThrough true
  ]),
  rule(linkClass, [
    textColor linkColor,
    underline 1
  ]),
  rule(hover(linkClass), [
    textColor linkHoverColor
  ]),
  rule(active(linkClass), [
    textColor linkActiveColor
  ]),
  rule(iconButtonClass, [
    justify Justify.center,
    align Align.center
  ]),
  rule(widgetIconClass, [
    clickThrough true
  ]),
  rule(sliderClass, [
    align Align.center
  ]),
  rule(widgetFillClass, [
    clickThrough true
  ]),
  rule(widgetKnobClass, [
    clickThrough true
  ]),
  rule(widgetRestClass, [
    clickThrough true
  ]),
  rule(widgetTrackClass, [
    clickThrough true
  ]),
  rule(progressClass, [
    align Align.stretch
  ]),
  rule(checkboxClass, [
    align Align.center
  ]),
  rule(checkboxClass > widgetBoxClass, [
    justify Justify.center,
    align Align.center,
    clickThrough true
  ]),
  rule(checkboxClass > widgetLabelClass, [
    clickThrough true
  ]),
  rule(radioClass, [
    align Align.center
  ]),
  rule(radioClass > widgetBoxClass, [
    justify Justify.center,
    align Align.center,
    clickThrough true
  ]),
  rule(radioClass > widgetLabelClass, [
    clickThrough true
  ]),
  rule(widgetMarkClass, [
    clickThrough true
  ]),
  rule(widgetCheckClass, [
    width 12,
    height 12,
    backgroundImage(checkIcon, slices(0))
  ]),
  rule(scrollbarClass, [
    align Align.stretch
  ]),
  rule(widgetThumbClass, [
    clickThrough true
  ]),
  rule(scrollbarClass > widgetThumbClass, [
    minSize 20
  ]),
  rule(scrollBoxClass, [
    overflow scroll,
    direction Direction.column,
    align Align.stretch
  ]),
  rule(scrollBoxClass > widgetBodyClass, [
    direction Direction.row,
    align Align.stretch,
    grow 1,
    shrink 1
  ]),
  rule(widgetBodyClass > widgetViewportClass, [
    direction Direction.column,
    overflow clip,
    grow 1,
    shrink 1
  ]),
  rule(progressClass > widgetLabelClass, [
    overlap true,
    justify Justify.center,
    align Align.center,
    clickThrough true
  ]),
  rule(windowFrameClass, [
    direction Direction.column,
    align Align.stretch
  ]),
  rule(windowClass, [
    direction Direction.column,
    align Align.stretch,
    overflow scroll,
    minWidth 120,
    minHeight 64
  ]),
  rule(windowClass > windowTitleClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(windowTitleClass > windowCaptionClass, [
    grow 1,
    shrink 1
  ]),
  rule(windowButtonClass, [
    justify Justify.center,
    align Align.center
  ]),
  rule(windowButtonClass > widgetMarkClass, [
    width 12,
    height 12
  ]),
  rule(windowCollapseClass > widgetMarkClass, [
    backgroundImage(collapseIcon, slices(0))
  ]),
  rule(checked(windowCollapseClass) > widgetMarkClass, [
    backgroundImage(expandIcon, slices(0))
  ]),
  rule(windowCloseClass > widgetMarkClass, [
    backgroundImage(closeIcon, slices(0))
  ]),
  rule(windowClass > windowBodyClass, [
    grow 1,
    shrink 1
  ]),
  rule(tabsClass, [
    overflow scroll,
    direction Direction.column,
    align Align.stretch
  ]),
  rule(tabsClass and widgetVerticalClass, [
    direction Direction.row
  ]),
  rule(tabsClass > tabStripClass, [
    direction Direction.row,
    align Align.stretch,
    overflow clip
  ]),
  rule((tabsClass and widgetVerticalClass) > tabStripClass, [
    direction Direction.column
  ]),
  rule(tabClass, [
    direction Direction.row,
    align Align.center,
    shrink 1
  ]),
  rule(tabClass > tabLabelClass, [
    shrink 1,
    clickThrough true
  ]),
  rule(tabCloseClass, [
    justify Justify.center,
    align Align.center
  ]),
  rule(tabCloseClass > widgetMarkClass, [
    width 12,
    height 12,
    backgroundImage(closeIcon, slices(0))
  ]),
  rule(tabsClass > tabPanelClass, [
    grow 1,
    shrink 1
  ]),
  rule(dockSpaceClass, [
    direction Direction.row,
    align Align.stretch,
    overflow fit
  ]),
  rule(dockFloatClass, [
    direction Direction.column,
    align Align.stretch
  ]),
  rule(dockSplitClass, [
    direction Direction.row,
    align Align.stretch,
    grow 1,
    shrink 1
  ]),
  rule(dockSplitClass and widgetVerticalClass, [
    direction Direction.column
  ]),
  rule(dockSplitterClass, [
    width 4
  ]),
  rule(dockSplitterClass and widgetVerticalClass, [
    width auto,
    height 4
  ]),
  rule(dockLeafClass, [
    grow 1,
    shrink 1,
    minWidth 60,
    minHeight 60
  ]),
  rule(dockGapClass, [
    minWidth 8,
    minHeight 8
  ]),
  rule(dockLeafClass > tabPanelClass, [
    direction Direction.column,
    align Align.stretch
  ]),
  rule(dockGlowClass, [
    clickThrough true,
    width 24
  ]),
  rule(dockGlowClass and widgetVerticalClass, [
    width auto,
    height 24
  ]),
  rule(dockTargetClass, [
    clickThrough true,
    zOrder 1
  ]),
  rule(dockMarkerClass, [
    clickThrough true,
    zOrder 1
  ]),
  rule(dockGhostClass, [
    clickThrough true,
    zOrder 1
  ]),
  rule(textInputClass, [
    align Align.center,
    overflow clip
  ]),
  rule(textAreaClass, [
    wrap true
  ]),
  rule(widgetTextClass, [
    clickThrough true
  ]),
  rule(widgetSelectionClass, [
    overlap true,
    clickThrough true,
    background color(1, 1, 1, 0.3)
  ]),
  rule(widgetCaretClass, [
    overlap true,
    clickThrough true,
    width 1,
    background color(1, 1, 1, 1)
  ]),
  rule(dropdownClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(dropdownClass > dropdownLabelClass, [
    grow 1,
    shrink 1,
    clickThrough true
  ]),
  rule(dropdownArrowClass, [
    width 12,
    height 12,
    clickThrough true,
    backgroundImage(chevronDownIcon, slices(0))
  ]),
  rule(checked(dropdownClass) > dropdownArrowClass, [
    backgroundImage(chevronUpIcon, slices(0))
  ]),
  rule(dropdownListClass, [
    direction Direction.column,
    align Align.stretch,
    zOrder 1
  ]),
  rule(dropdownListClass > scrollBoxClass, [
    maxHeight 240
  ]),
  rule(dropdownOptionClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(dropdownOptionClass > dropdownLabelClass, [
    clickThrough true
  ]),
  rule(tooltipClass, [
    clickThrough true,
    zOrder 3
  ]),
  rule(dragPreviewClass, [
    clickThrough true,
    zOrder 3
  ]),
  rule(dropMarkerClass, [
    clickThrough true,
    zOrder 3,
    width 2,
    height 2
  ]),
  rule(modalBackdropClass, [
    zOrder 2
  ]),
  rule(popupClass, [
    direction Direction.column,
    zOrder 1
  ]),
  rule(tooltipLabelClass, [
    clickThrough true
  ]),
  rule(colorButtonClass, [
    direction Direction.row,
    align Align.stretch,
    width 24,
    height 24
  ]),
  rule(colorSwatchClass, [
    grow 1,
    direction Direction.row,
    align Align.stretch,
    clickThrough true,
    backgroundImage(checkerIcon, slices(0), fill = Fill.tile)
  ]),
  rule(colorPickerClass, [
    direction Direction.column,
    align Align.stretch,
    alignSelf Align.start,
    gap 8
  ]),
  rule(colorFieldClass, [
    width 160,
    height 160,
    direction Direction.row,
    align Align.stretch
  ]),
  rule(colorHueClass, [
    width 16,
    align Align.stretch
  ]),
  rule(colorAlphaClass, [
    width 16,
    align Align.stretch,
    backgroundImage(checkerIcon, slices(0), fill = Fill.tile)
  ]),
  rule(colorHandleClass, [
    width 12,
    height 12,
    clickThrough true
  ]),
  rule(colorHueClass > colorHandleClass, [
    width 16,
    height 6
  ]),
  rule(colorAlphaClass > colorHandleClass, [
    width 16,
    height 6
  ]),
  rule(colorChannelClass, [
    direction Direction.row,
    align Align.center,
    gap 8
  ]),
  rule(colorChannelBarClass, [
    grow 1,
    height 16,
    align Align.stretch
  ]),
  rule(colorChannelBarClass > colorHandleClass, [
    width 6,
    height 16
  ]),
  rule(colorChannelValueClass, [
    width 28,
    clickThrough true
  ]),
  rule(collapsingHeaderClass, [
    direction Direction.column,
    align Align.stretch
  ]),
  rule(collapsingBarClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(collapsingBarClass > widgetMarkClass, [
    width 12,
    height 12,
    clickThrough true,
    backgroundImage(expandIcon, slices(0))
  ]),
  rule(checked(collapsingBarClass) > widgetMarkClass, [
    backgroundImage(collapseIcon, slices(0))
  ]),
  rule(collapsingBarClass > widgetLabelClass, [
    grow 1,
    shrink 1,
    clickThrough true
  ]),
  rule(collapsingBodyClass, [
    direction Direction.column,
    align Align.stretch
  ]),
  rule(menuBarClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(menuListClass, [
    direction Direction.column,
    align Align.stretch,
    zOrder 1
  ]),
  rule(menuItemClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(menuItemClass > menuMarkClass, [
    width 12,
    height 12,
    justify Justify.center,
    align Align.center,
    clickThrough true
  ]),
  rule(menuMarkClass > widgetMarkClass, [
    clickThrough true
  ]),
  rule(menuItemClass > widgetLabelClass, [
    grow 1,
    shrink 1,
    clickThrough true
  ]),
  rule(menuShortcutClass, [
    clickThrough true
  ]),
  rule(menuArrowClass, [
    width 12,
    height 12,
    clickThrough true,
    backgroundImage(chevronRightIcon, slices(0))
  ]),
  rule(selectableClass, [
    direction Direction.row,
    align Align.center,
    alignSelf Align.stretch
  ]),
  rule(selected(selectableClass), [
    background selectedColor
  ]),
  rule(selectableClass > widgetLabelClass, [
    grow 1,
    shrink 1,
    clickThrough true
  ]),
  rule(separatorClass, [
    direction Direction.row,
    align Align.center,
    alignSelf Align.stretch,
    clickThrough true
  ]),
  rule(separatorClass and widgetVerticalClass, [
    direction Direction.column
  ]),
  rule(separatorLineClass, [
    grow 1,
    shrink 1,
    height 1,
    clickThrough true,
    background color(1, 1, 1, 0.2)
  ]),
  rule((separatorClass and widgetVerticalClass) > separatorLineClass, [
    width 1,
    height auto
  ]),
  rule(separatorClass > widgetLabelClass, [
    clickThrough true
  ]),
  rule(dragInputClass, [
    justify Justify.center,
    align Align.center,
    overflow clip
  ]),
  rule(dragInputClass and textInputClass, [
    justify Justify.start
  ]),
  rule(vectorInputClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(componentClass, [
    direction Direction.row,
    align Align.stretch,
    padding(0, 0, 0, 3),
    clickThrough true
  ]),
  rule(vectorInputClass > componentClass, [
    width 1,
    grow 1,
    shrink 1
  ]),
  rule(matrixRowClass > componentClass, [
    width 1,
    grow 1,
    shrink 1
  ]),
  rule(componentClass > numberInputClass, [
    width 1,
    grow 1,
    shrink 1
  ]),
  rule(componentClass > dragInputClass, [
    width 1,
    grow 1,
    shrink 1
  ]),
  rule(componentAccentClass, [
    overlap true,
    alignSelf Align.stretch,
    width 12,
    radius(6, 0, 0, 6),
    clickThrough true
  ]),
  rule(componentAccentClass and componentXClass, [
    background xAxisColor
  ]),
  rule(componentAccentClass and componentYClass, [
    background yAxisColor
  ]),
  rule(componentAccentClass and componentZClass, [
    background zAxisColor
  ]),
  rule(componentAccentClass and componentWClass, [
    background wAxisColor
  ]),
  rule(fillInputClass > fillBarClass, [
    overlap true,
    alignSelf Align.stretch,
    clickThrough true,
    background fillColor
  ]),
  rule(fillInputClass > widgetLabelClass, [
    clickThrough true
  ]),
  rule(matrixInputClass, [
    direction Direction.column,
    align Align.stretch
  ]),
  rule(matrixRowClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(stepperClass, [
    direction Direction.row,
    align Align.stretch
  ]),
  rule(stepperClass > numberInputClass, [
    width 1,
    grow 1,
    shrink 1
  ]),
  rule(stepperButtonClass, [
    justify Justify.center,
    align Align.center
  ]),
  rule(chipInputClass, [
    direction Direction.row,
    align Align.center
  ]),
  rule(chipListClass, [
    direction Direction.row,
    align Align.center,
    grow 1,
    shrink 1,
    horizontalOverflow fit,
    verticalOverflow clip,
    clickThrough true
  ]),
  rule(chipListClass > textInputClass, [
    width 1,
    minWidth 40,
    grow 1,
    shrink 1
  ]),
  rule(chipItemClass, [
    direction Direction.row,
    align Align.center,
    shrink 1,
    clickThrough true
  ]),
  rule(chipLabelClass, [
    shrink 1,
    clickThrough true
  ]),
  rule(chipCloseClass, [
    justify Justify.center,
    align Align.center
  ]),
  rule(chipCloseClass > widgetMarkClass, [
    width 10,
    height 10,
    clickThrough true,
    backgroundImage(closeIcon, slices(0))
  ]),
] & focusRules()

var builtinIndex = indexOf(builtinRules)

const
  styleCacheLimit = 4096
  stateOrder = [
    PropertyKind.hover,
    PropertyKind.active,
    PropertyKind.disabled,
    PropertyKind.checked,
    PropertyKind.front,
    PropertyKind.selected,
    PropertyKind.focus,
    PropertyKind.dragged,
    PropertyKind.dropTarget
  ]


proc specificity(selector: Selector): int =
  result = selector.classes.len + selector.parent.len + selector.states.card + selector.parentStates.card

  for ancestor in selector.ancestors:
    result += ancestor.classes.len + ancestor.states.card


proc containsAll(classes, required: openArray[Class]): bool =
  for class in required:
    if class notin classes:
      return false

  true


proc matchesAncestors(selector: Selector; ancestors: openArray[Ancestor]): bool =
  if selector.ancestors.len > ancestors.len:
    return false

  for level, required in selector.ancestors:
    if not (required.states <= ancestors[level].states and ancestors[level].classes.containsAll(required.classes)):
      return false

  true


proc matches(
  selector: Selector;
  classes, parentClasses: openArray[Class];
  states, parentStates: set[PropertyKind];
  ancestors: openArray[Ancestor]
): bool =
  if selector.classes.len == 0:
    return false

  if not (selector.states <= states and selector.parentStates <= parentStates):
    return false

  if not (classes.containsAll(selector.classes) and parentClasses.containsAll(selector.parent)):
    return false

  selector.matchesAncestors(ancestors)


proc statesOf(
  hovered, pressed, disabled, checked, front, selected, focused, dragged, dropTarget: bool
): set[PropertyKind] =
  if hovered:
    result.incl PropertyKind.hover

  if pressed:
    result.incl PropertyKind.active

  if disabled:
    result.incl PropertyKind.disabled

  if checked:
    result.incl PropertyKind.checked

  if front:
    result.incl PropertyKind.front

  if selected:
    result.incl PropertyKind.selected

  if focused:
    result.incl PropertyKind.focus

  if dragged:
    result.incl PropertyKind.dragged

  if dropTarget:
    result.incl PropertyKind.dropTarget


proc dropDuplicates(values: var seq[int]) =
  var kept = 0

  for position in 0 ..< values.len:
    if kept == 0 or values[kept - 1] != values[position]:
      values[kept] = values[position]
      inc kept

  values.setLen(kept)


proc gather(index: var RuleIndex; classes: openArray[Class]) =
  index.found.setLen(0)

  for class in classes:
    index.byClass.withValue(class, rules):
      index.found.add rules[]

  index.found.sort()
  index.found.dropDuplicates()


proc addEntries(entries: var seq[Entry]; theme: Theme; index: int; states: set[PropertyKind]) =
  let specificity = theme.rules[index].selector.specificity
  entries.add Entry(specificity: specificity, order: entries.len, rule: index, base: true)

  for state in stateOrder:
    if state in states and state in theme.index.states[index]:
      entries.add Entry(specificity: specificity + 1, order: entries.len, rule: index, state: state)


proc gatherEntries(
  theme: Theme;
  classes, parentClasses: openArray[Class];
  states, parentStates: set[PropertyKind];
  ancestors: openArray[Ancestor]
) =
  theme.index.gather(classes)
  theme.entries.setLen(0)

  for index in theme.index.found:
    if theme.rules[index].selector.matches(classes, parentClasses, states, parentStates, ancestors):
      theme.entries.addEntries(theme, index, states)

  theme.entries.sort(proc (a, b: Entry): int = cmp((a.specificity, a.order), (b.specificity, b.order)))


proc applyEntries(computed: var ComputedStyle; theme: Theme) =
  for entry in theme.entries:
    let properties {.cursor.} = theme.rules[entry.rule].properties

    if entry.base:
      computed.apply(properties)
    else:
      computed.applyState(properties, entry.state)


proc hasNested(index: RuleIndex; classes: openArray[Class]): bool =
  for nested in index.nested:
    if nested in classes:
      return true


proc hasNestedRules*(theme: Theme; classes: openArray[Class]): bool =
  builtinIndex.hasNested(classes) or not theme.isNil and theme.index.hasNested(classes)


proc ruleStyle(
  theme: Theme;
  classes, parentClasses: openArray[Class];
  states, parentStates: set[PropertyKind];
  ancestors: openArray[Ancestor]
): ComputedStyle =
  result = ComputedStyle()
  builtinIndex.gather(classes)

  for index in builtinIndex.found:
    if builtinRules[index].selector.matches(classes, parentClasses, states, parentStates, ancestors):
      result.apply(builtinRules[index].properties)

  if not theme.isNil:
    theme.gatherEntries(classes, parentClasses, states, parentStates, ancestors)
    result.applyEntries(theme)


proc same[T](stored: seq[T]; values: openArray[T]): bool =
  if stored.len != values.len:
    return false

  for index, value in values:
    if stored[index] != value:
      return false

  true


proc holds(
  key: StyleKey;
  classes, parentClasses: openArray[Class];
  states, parentStates: set[PropertyKind];
  ancestors: openArray[Ancestor]
): bool =
  key.states == states and key.parentStates == parentStates and key.classes.same(classes) and
    key.parentClasses.same(parentClasses) and key.ancestors.same(ancestors)


proc keyHash(
  classes, parentClasses: openArray[Class];
  states, parentStates: set[PropertyKind];
  ancestors: openArray[Ancestor]
): Hash =
  result = hash(classes) !& hash(parentClasses) !& hash(states) !& hash(parentStates)

  for ancestor in ancestors:
    result = result !& hash(ancestor.classes) !& hash(ancestor.states)

  result = !$result


proc cachedRuleStyle(
  theme: Theme;
  classes, parentClasses: openArray[Class];
  states, parentStates: set[PropertyKind];
  ancestors: openArray[Ancestor]
): ComputedStyle =
  if theme.isNil:
    return theme.ruleStyle(classes, parentClasses, states, parentStates, ancestors)

  let hashed = keyHash(classes, parentClasses, states, parentStates, ancestors)

  theme.styles.withValue(hashed, cached):
    if cached.key.holds(classes, parentClasses, states, parentStates, ancestors):
      return cached.style

  result = theme.ruleStyle(classes, parentClasses, states, parentStates, ancestors)

  if theme.styles.len >= styleCacheLimit:
    theme.styles.clear()

  theme.styles[hashed] = CachedStyle(
    key: StyleKey(
      classes: @classes,
      parentClasses: @parentClasses,
      states: states,
      parentStates: parentStates,
      ancestors: @ancestors
    ),
    style: result
  )


proc compute*(
  theme: Theme;
  classes, parentClasses: openArray[Class];
  inline: openArray[Property];
  hovered = false;
  pressed = false;
  disabled = false;
  parentStates: set[PropertyKind] = {};
  checked = false;
  front = false;
  focused = false;
  selected = false;
  dragged = false;
  dropTarget = false;
  ancestors: openArray[Ancestor] = []
): ComputedStyle =
  let states = statesOf(hovered, pressed, disabled, checked, front, selected, focused, dragged, dropTarget)
  result = theme.cachedRuleStyle(classes, parentClasses, states, parentStates, ancestors)

  result.apply(inline)

  if hovered:
    result.applyState(inline, PropertyKind.hover)

  if pressed:
    result.applyState(inline, PropertyKind.active)

  if disabled:
    result.applyState(inline, PropertyKind.disabled)

  if checked:
    result.applyState(inline, PropertyKind.checked)

  if front:
    result.applyState(inline, PropertyKind.front)

  if selected:
    result.applyState(inline, PropertyKind.selected)

  if focused:
    result.applyState(inline, PropertyKind.focus)

  if dragged:
    result.applyState(inline, PropertyKind.dragged)

  if dropTarget:
    result.applyState(inline, PropertyKind.dropTarget)


{.pop.}
