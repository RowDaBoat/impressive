import std/hashes
import chroma

type
  ImageId* = distinct Hash

  Image* = object
    id*: ImageId
    width*, height*: int
    pixels*: seq[ColorRGBA]

proc `==`*(a, b: ImageId): bool {.borrow.}
proc hash*(id: ImageId): Hash {.borrow.}

proc image*(width, height: int; pixels: openArray[ColorRGBA]): Image =
  assert pixels.len == width * height
  var identity = hash((width, height))
  for pixel in pixels:
    identity = identity !& hash((pixel.r, pixel.g, pixel.b, pixel.a))
  Image(id: ImageId(!$identity), width: width, height: height, pixels: @pixels)
