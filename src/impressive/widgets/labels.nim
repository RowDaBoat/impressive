import ../style
import ../core {.all.}


template text*(ui: var Ui; content: string; class: openArray[Class]; style: openArray[Property]): Handle =
  ui.box(content, withClass(textClass, class), style):
    discard

template text*(ui: var Ui; content: string): Handle =
  ui.text(content, [], [])

template text*(ui: var Ui; content: string; class: openArray[Class]): Handle =
  ui.text(content, class, [])

template text*(ui: var Ui; content: string; style: openArray[Property]): Handle =
  ui.text(content, [], style)

template button*(ui: var Ui; label: string; class: openArray[Class]; style: openArray[Property]): Handle =
  ui.box(label, withClass(buttonClass, class), style):
    discard

template button*(ui: var Ui; label: string): Handle =
  ui.button(label, [], [])

template button*(ui: var Ui; label: string; class: openArray[Class]): Handle =
  ui.button(label, class, [])

template button*(ui: var Ui; label: string; style: openArray[Property]): Handle =
  ui.button(label, [], style)
