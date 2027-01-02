packageName   = "impressive"
version       = "0.0.1"
author        = "RowDaBoat, Arkl1te"
description   = "A styled UI library for Nim. Immediate/retained hybrid, renderer and window agnostic."
license       = "ISC"
srcDir        = "src"
binDir        = "bin"
bin           = @["main"]

requires "nim >= 2.0.0"
requires "https://github.com/treeform/vmath"
requires "https://github.com/treeform/chroma"
requires "https://github.com/jangko/nimPNG"
requires "https://github.com/RowDaBoat/truetypenim"

feature "opengl":
  requires "https://github.com/nim-lang/opengl"

feature "nglfw":
  requires "https://github.com/RowDaBoat/nglfw"

task stylecheck, "Checks the mechanical code style rules from agents.md":
  exec "nim r --hints:off tools/stylecheck.nim"
