# IIP-1 - Ids
**Status:** Open


## Bug
A widget's ID is the hash of its call site only: the source position of the `ui` argument (`callSite`), combined with `instantiationInfo(-1)`. Two widgets declared from the same call site in one frame share an ID:

```nim
for item in items:
  ui.button(item.name)

proc counterButton(ui: var Ui; clicks: var int) =
  ui.button("Count")

counterButton(ui, a)
counterButton(ui, b)
```

Every button in the loop gets the same ID, and so do both `counterButton` buttons, since the call site is the line inside the proc. Sharing an ID means sharing `activeId`, so pressing one presses all of them, and `currentBounds` keeps only the last one's bounds, so the others hit-test against the wrong rectangle.

Conditional declaration is not affected: a skipped widget keeps its call-site ID and drops its bounds after one frame.


## Fix
Combine the call site with an ID stack:
- `ui.keyed(key)` pushes a caller key for the duration of its block, for loops and repeated helper calls.
- Container widgets push their own ID, so a child's ID includes its parent's, as the design brief specifies.

A widget's ID becomes `hash(stack top, call site)`.


## Notes
`instantiationInfo(-1)` alone is not enough: when a library template such as `button` calls `box`, it reports the line inside `button`, so every button shared one ID. The `ui` argument keeps the caller's position through any number of template layers.


## References
- `src/impressive.nim` — `callSite`, `callSiteId`, `box`, `boxAt`, `previousBounds`, `currentBounds`
- Design brief, API model — "IDs" and "Two ID traps to design around"
