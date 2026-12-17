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
requires "https://github.com/jangko/nimPNG"
requires "https://github.com/RowDaBoat/truetypenim"

feature "opengl":
  requires "opengl"

feature "nglfw":
  requires "nglfw"

task stylecheck, "Checks the mechanical code style rules from agents.md":
  exec "nim r --hints:off tools/stylecheck.nim"
