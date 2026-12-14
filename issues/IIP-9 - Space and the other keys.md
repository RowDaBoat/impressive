# IIP-9 - Space and the other keys
**Status:** Open


## Requirement
Apps need shortcuts on any key, and to know when a key is released or held. `Key` only has the keys text fields use (arrows, home, end, page up and down, enter, escape, backspace, delete, a, c, v, x, y, z); Space only arrives as a typed `" "` character.


## Solution
- The full key set in `Key`, with key down and key up events from the platforms.
- Per-key queries (`ui.keyPressed(key)`, `ui.keyHeld(key)`, `ui.keyReleased(key)`) that report nothing while a text field has focus, unless asked to.
