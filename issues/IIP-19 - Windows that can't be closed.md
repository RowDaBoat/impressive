# IIP-19 - Windows that can't be closed
**Status:** Open


## Requirement
Apps with fixed panes need windows without a close button. `ui.tab` takes `closable`, but a docked window's tab always has the button (`dockTab` passes `true` to `tabButton`), and so does a floating window's title bar. A pane closed by accident is gone until the app offers a way to open it again, and a theme can only shrink the button out of sight, with `maxWidth 0.01` on `tabCloseClass`.


## Solution
A `closable` style property for windows, on by default, like `movable` and `resizable`:

```nim
ui.window(preview, "Preview", [closable false]):
  ui.text("Always there")
```

When off, neither the docked tab nor the title bar has a close button. `state.open`, and Escape on modals, work as before.

`openWindow` already probes the window's style for `modal` before docking it, so `closable` can be read there and passed on to `dockTab`.
