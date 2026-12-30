packageName   = "examples"
version       = "0.0.1"
author        = "RowDaBoat, Arkl1te"
description   = "Impressive examples"
license       = "ISC"
srcDir        = "."
bin           = @["example", "layers", "shards"]

requires "nim >= 2.2.10"
requires "https://github.com/RowDaBoat/nglfw"
requires "opengl"
requires "vmath"
requires "chroma"
requires "https://github.com/jangko/nimPNG"
