# IIP-9 - Space and the other keys
**Status:** Closed


## Requirement
Apps need shortcuts on any key, and to know when a key is released or held. `Key` only has the keys text fields use (arrows, home, end, page up and down, enter, escape, backspace, delete, a, c, v, x, y, z); Space only arrives as a typed `" "` character.


## Solution
- The full key set in `Key`, with key down and key up events from the platforms.
- Per-key queries (`ui.keyPressed(key)`, `ui.keyHeld(key)`, `ui.keyReleased(key)`) that report nothing while a text field has focus, unless asked to.


## Resolution
Not pursued. Impressive handles only the input it needs itself: `Key` carries the keys its widgets use (navigation, editing, `spaceKey` and `tabKey` for activation and focus, and the text shortcut letters), with key down events from the platform. Shortcuts and other keys, key up and held state are the app's to handle from the events it feeds to `ui.frame`, so no full key set or per-key queries are added. Reopen if a widget needs a key that `Key` lacks.
