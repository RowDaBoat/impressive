# IIP-20 - Menu items with their own content
**Status:** Open


## Requirement
Apps need menu items that show more than a mark, a label and a shortcut: an icon, a color swatch, the shape of a curve. `ui.option` and `ui.selectable` take a body, `ui.menuItem` doesn't.

A box inside a menu doesn't act as an item: clicking it leaves the menu open, and moving onto it leaves the submenu next to it open.


## Solution
`ui.menuItem` with a body, in its plain, check and radio forms. The body takes the label's place between the mark and the shortcut, and the label remains as the item's key:

```nim
let easeIn = ui.menuItem("Ease in"):
  ui.image(easeInIcon)
  ui.text("Ease in", [widgetLabelClass])

if easeIn.clicked:
  curve = easeInCurve
```
