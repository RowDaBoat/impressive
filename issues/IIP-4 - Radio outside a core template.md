# IIP-4 - Radio outside a core template
**Status:** Closed


## Bug
`ui.radio` doesn't compile unless the call sits in the body of a core template such as `ui.box` or `ui.keyed`:

```nim
import impressive

proc quality(ui: var Ui; choice: var int) =
  discard ui.radio(choice, 2, "High")
```

```
widgets/radios.nim(33, 9) Error: 'changed(result)' cannot be assigned to
```

`radioAt` is generic, so its body is checked where it's instantiated, and `result.changed = clicked` can't reach `Handle`'s private field from there: `changed` resolves to the exported `changed` proc. Wrapped in `ui.box` or `ui.keyed` the same call compiles, which is why the example, whose radios all sit in such bodies, never showed it.


## Fix
Set the field through a non-generic proc in `widgets/radios.nim`, which needs `privateAccess(Handle)` (and `std/importutils`):

```nim
proc markChanged(handle: var Handle; changed: bool) =
  handle.changed = changed
```

and `result.markChanged(clicked)` in `radioAt`. `privateAccess(Handle)` alone doesn't fix it: the generic body still can't use it.


## Resolution
`radioAt` sets `changed` through the non-generic `markChanged` proc in `widgets/radios.nim`, which holds `privateAccess(Handle)`, so `ui.radio` compiles outside the body of a core template.
