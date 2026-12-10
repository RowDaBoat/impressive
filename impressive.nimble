packageName   = "impressive"
version       = "0.0.1"
author        = "RowDaBoat, Arkl1te"
description   = "A styled UI library for Nim. Immediate/retained hybrid, renderer and window agnostic."
license       = "ISC"
srcDir        = "src"
binDir        = "bin"
bin           = @["main"]

requires "nim >= 2.0.0"
requires "vmath"
requires "chroma"

feature "opengl":
  requires "opengl"

feature "nglfw":
  requires "nglfw"
