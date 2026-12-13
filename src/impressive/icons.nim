import chroma
import nimPNG
import image


proc png*(data: string): Image =
  let decoded = decodePNG32(data)
  var pixels = newSeq[ColorRGBA](decoded.width * decoded.height)

  for index in 0 ..< pixels.len:
    let offset = index * 4
    pixels[index] = rgba(decoded.data[offset].uint8, decoded.data[offset + 1].uint8, decoded.data[offset + 2].uint8, decoded.data[offset + 3].uint8)

  image(decoded.width, decoded.height, pixels)


const
  checkData = staticRead("icons/check.png")
  collapseData = staticRead("icons/collapse.png")
  expandData = staticRead("icons/expand.png")
  closeData = staticRead("icons/close.png")

let
  checkIcon* = png(checkData)
  collapseIcon* = png(collapseData)
  expandIcon* = png(expandData)
  closeIcon* = png(closeData)
  builtinIcons* = [checkIcon, collapseIcon, expandIcon, closeIcon]
