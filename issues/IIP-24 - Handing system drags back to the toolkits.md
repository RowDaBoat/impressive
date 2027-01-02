# IIP-24 - Handing system drags back to the toolkits
**Status:** Open


## Requirement
No toolkit does drag and drop with the OS completely, so `platforms/systemdrags` does it itself for macOS, Windows, X11 and Wayland. That is a lot of native code to maintain. As GLFW, SDL3 and Windy gain support, they should eat away at it until it can be removed.


## Solution
- Check what GLFW, SDL3 and Windy support on each of their releases, and when writing the SDL3 and Windy backends.
- When a toolkit fully covers a feature on a platform, use it there and delete ours, if no other backend needs it.
- Keep the API as it is: `Files`, `Url` and `Text` on `dragSource` and `dropTarget`, the drag events, and `ui.systemDrag`.


## What is missing today
- **GLFW**: receives files only, and only on drop. No hover, urls, text, or dragging out. See its issue 1898 and pull request 2128.
- **SDL3**: receives files and text, with the position while hovering. Doesn't say what is being dragged until the drop, can't refuse it, loses links on Linux, and can't drag out.
- **Windy**: receives files only, and only on drop.


## What a toolkit needs to replace ours
- Files, urls and text, in and out.
- Position and content while hovering, not just on drop.
- Accepting or refusing while hovering, so the cursor and the other app know.
- Starting a drag from the app, and knowing when it ends.


## Sharing the window with a toolkit
Toolkits listen for drops too, and a new backend has to keep them out of the way:
- **Windows**: ours unregisters the window from `WM_DROPFILES`. SDL3 registers its own OLE drop target, so it has to be turned off first.
- **X11**: ours uses its own connection, and takes the drag messages out of the toolkit's with `XESetWireToEvent`, toolkits never see the drag. An `XdndProxy` window is not enough, KWin ignores it for drags from Wayland apps.
- **Wayland**: a toolkit's `wl_data_device` gets the same drags. GLFW's ends text drags under sway, and freezes the app when its own link or file is dropped back. `NativeWindow.dataDevice` takes the toolkit's device, and its events wait while there is a drag. `glfwdevice.c` gets it from GLFW's internals, SDL3 and Windy need an equivalent.


## Constraints
- Wayland or X11 is chosen when compiling, with `-d:wayland`, as `nglfw` does.
- On X11, a drag doesn't wake up an app blocked waiting for events. Wait with a timeout.
- On Windows, the app's loop stops while dragging out. Windows are only redrawn if their refresh callback draws.
- On Wayland, dragging out shows no preview next to the cursor.
