# IIP-21 - Selecting text from the app
**Status:** Open


## Requirement
Apps need to select the text of a field they focus: a rename field opens with the whole name selected, a save dialog with the name but not its extension. `ui.focus` and `ui.focusNext` leave the caret at the start with nothing selected, and nothing public moves it, so typing adds to the old name instead of replacing it.


## Solution
`ui.selectText(handle, range)`, for text inputs and text areas, focuses the field and selects that range of its text, or all of it when no range is given:

```nim
let field = ui.textInput(name, "File name")

if opening:
  ui.selectText(field, 0 ..< name.splitFile.name.len)
```

An empty range places the caret. The range is in bytes, like the caret, limited to the text and snapped to whole characters.
