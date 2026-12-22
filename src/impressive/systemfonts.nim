{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/os
import std/strutils
import std/unicode

when defined(windows):
  proc GetUserDefaultUILanguage(): uint16 {.stdcall, dynlib: "kernel32", importc.}

when not defined(windows) and not defined(macosx):
  import std/algorithm
  import std/dynlib

type
  SystemFace* = object
    path*: string
    index*: int

const
  fallbackCjkLanguage = "zh-cn"
  familiesByLanguage = [
    ("ja", @[
      "Noto Sans CJK JP",
      "Source Han Sans JP",
      "Source Han Sans",
      "Noto Sans JP",
      "IPAexGothic",
      "IPAGothic",
      "VL Gothic",
      "TakaoGothic",
      "Yu Gothic",
      "Meiryo",
      "MS Gothic"
    ]),
    ("zh-cn", @[
      "Noto Sans CJK SC",
      "Source Han Sans SC",
      "Source Han Sans CN",
      "Noto Sans SC",
      "WenQuanYi Micro Hei",
      "WenQuanYi Zen Hei",
      "Microsoft YaHei",
      "SimHei",
      "Droid Sans Fallback"
    ]),
    ("zh-tw", @[
      "Noto Sans CJK TC",
      "Source Han Sans TC",
      "Source Han Sans TW",
      "Noto Sans TC",
      "Microsoft JhengHei",
      "Noto Sans CJK HK",
      "WenQuanYi Micro Hei"
    ]),
    ("zh-hk", @[
      "Noto Sans CJK HK",
      "Source Han Sans HK",
      "Noto Sans HK",
      "Noto Sans CJK TC",
      "Source Han Sans TC",
      "Microsoft JhengHei"
    ]),
    ("ko", @[
      "Noto Sans CJK KR",
      "Source Han Sans KR",
      "Source Han Sans K",
      "Noto Sans KR",
      "NanumGothic",
      "Malgun Gothic",
      "Gulim"
    ])
  ]


proc isKana(rune: Rune): bool =
  let codepoint = rune.int
  codepoint in 0x3040 .. 0x30FF or codepoint in 0x31F0 .. 0x31FF or codepoint in 0xFF66 .. 0xFF9F


proc isHangul(rune: Rune): bool =
  let codepoint = rune.int
  codepoint in 0x1100 .. 0x11FF or codepoint in 0x3130 .. 0x318F or codepoint in 0xAC00 .. 0xD7AF


proc isSharedCjk(rune: Rune): bool =
  let codepoint = rune.int
  codepoint in 0x2E80 .. 0x2FFF or codepoint in 0x3000 .. 0x303F or codepoint in 0x3190 .. 0x31EF or
    codepoint in 0x3200 .. 0x33FF or codepoint in 0x3400 .. 0x4DBF or codepoint in 0x4E00 .. 0x9FFF or
    codepoint in 0xF900 .. 0xFAFF or codepoint in 0xFE30 .. 0xFE4F or codepoint in 0xFF00 .. 0xFF65 or
    codepoint in 0xFFE0 .. 0xFFEF or codepoint in 0x20000 .. 0x3FFFF


proc isPrivateUse*(rune: Rune): bool =
  let codepoint = rune.int
  codepoint in 0xE000 .. 0xF8FF or codepoint in 0xF0000 .. 0x10FFFF


proc chineseRegion(subtags: seq[string]): string =
  if "hk" in subtags or "mo" in subtags:
    return "zh-hk"

  if "tw" in subtags or "hant" in subtags:
    return "zh-tw"

  "zh-cn"


proc cjkLanguage(tag: string): string =
  let subtags = tag.split({'.', '@'})[0].toLowerAscii.replace('_', '-').split('-')

  case subtags[0]
  of "ja": "ja"
  of "ko": "ko"
  of "zh": subtags.chineseRegion
  else: ""


when defined(windows):
  proc localeTag(): string =
    case GetUserDefaultUILanguage().int
    of 0x0411: "ja"
    of 0x0412: "ko"
    of 0x0404: "zh-tw"
    of 0x0C04, 0x1404: "zh-hk"
    of 0x0804, 0x1004: "zh-cn"
    else: ""

else:
  proc localeTag(): string =
    for variable in ["LC_ALL", "LC_CTYPE", "LANG"]:
      result = getEnv(variable)

      if result.len > 0:
        return


proc defaultCjkLanguage*(): string =
  result = cjkLanguage(localeTag())

  if result.len == 0:
    result = fallbackCjkLanguage


proc cjkLanguageOf*(rune: Rune; language, fallback: string): string =
  if rune.isKana:
    return "ja"

  if rune.isHangul:
    return "ko"

  if not rune.isSharedCjk:
    return ""

  result = cjkLanguage(language)

  if result.len == 0:
    result = fallback


proc familiesFor(language: string): seq[string] =
  for (familyLanguage, families) in familiesByLanguage:
    if familyLanguage == language:
      return families


when defined(windows):
  const
    languageFiles = [
      ("ja", @["YuGothR.ttc", "meiryo.ttc", "msgothic.ttc"]),
      ("zh-cn", @["msyh.ttc", "simhei.ttf", "simsun.ttc"]),
      ("zh-tw", @["msjh.ttc", "mingliu.ttc"]),
      ("zh-hk", @["msjh.ttc", "mingliu.ttc"]),
      ("ko", @["malgun.ttf", "gulim.ttc"])
    ]
    otherFiles = [
      "segoeui.ttf",
      "seguisym.ttf",
      "arial.ttf",
      "Nirmala.ttc",
      "Nirmala.ttf",
      "LeelawUI.ttf",
      "ebrima.ttf",
      "gadugi.ttf",
      "himalaya.ttf",
      "javatext.ttf",
      "mmrtext.ttf",
      "monbaiti.ttf",
      "msyi.ttf",
      "phagspa.ttf",
      "taile.ttf",
      "seguiemj.ttf",
      "tahoma.ttf"
    ]


  proc fontsDirectory(): string =
    getEnv("WINDIR", "C:\\Windows") / "Fonts"

elif defined(macosx):
  const
    languageFiles = [
      ("ja", @["ヒラギノ角ゴシック W3.ttc"]),
      ("zh-cn", @["Hiragino Sans GB.ttc"]),
      ("ko", @["AppleSDGothicNeo.ttc"])
    ]
    otherFiles = ["Supplemental/Arial Unicode.ttf"]


  proc fontsDirectory(): string =
    "/System/Library/Fonts"


when defined(windows) or defined(macosx):
  proc addUnique(files: var seq[string]; file: string) =
    if file notin files:
      files.add file


  proc filesFor(language: string): seq[string] =
    for (fileLanguage, files) in languageFiles:
      if fileLanguage == language:
        return files


  proc candidateFiles(language: string): seq[string] =
    result = filesFor(language)

    for file in otherFiles:
      result.addUnique file

    for (fileLanguage, files) in languageFiles:
      for file in files:
        result.addUnique file


  proc systemCandidates*(rune: Rune; language: string): seq[SystemFace] =
    let directory = fontsDirectory()

    for file in candidateFiles(language):
      let path = directory / file

      if fileExists(path):
        result.add SystemFace(path: path)

else:
  type
    FontSet = object
      count: cint
      capacity: cint
      fonts: ptr UncheckedArray[pointer]

    Fontconfig = object
      loaded: bool
      createPattern: proc (): pointer {.cdecl.}
      destroyPattern: proc (pattern: pointer) {.cdecl.}
      addCharset: proc (pattern: pointer; name: cstring; charset: pointer): cint {.cdecl.}
      createCharset: proc (): pointer {.cdecl.}
      addCharacter: proc (charset: pointer; character: uint32): cint {.cdecl.}
      destroyCharset: proc (charset: pointer) {.cdecl.}
      createObjectSet: proc (): pointer {.cdecl.}
      addObject: proc (objects: pointer; name: cstring): cint {.cdecl.}
      destroyObjectSet: proc (objects: pointer) {.cdecl.}
      listFonts: proc (config, pattern, objects: pointer): ptr FontSet {.cdecl.}
      destroyFontSet: proc (fonts: ptr FontSet) {.cdecl.}
      getString: proc (pattern: pointer; name: cstring; index: cint; value: ptr cstring): cint {.cdecl.}
      getInteger: proc (pattern: pointer; name: cstring; index: cint; value: ptr cint): cint {.cdecl.}

    RankedFace = tuple
      preference: int
      monospace: int
      serif: int
      slanted: int
      weightDistance: int
      emoji: int
      family: string
      path: string
      index: int

  const
    regularWeight = 80
    monospaceSpacing = 100
    listedProperties = ["family", "file", "index", "weight", "slant", "spacing", "fontformat"]
    readableExtensions = [".ttf", ".otf", ".ttc", ".otc"]
    readableFormats = ["", "TrueType", "CFF"]
    serifMarkers = ["serif", "mincho", "ming", "song", "batang"]

  var fontconfig: Fontconfig
  var fontconfigTried = false


  proc openFontconfig(): LibHandle =
    result = loadLib("libfontconfig.so.1")

    if result.isNil:
      result = loadLib("libfontconfig.so")


  proc bindFontconfig(library: LibHandle): bool =
    template bindSymbol(field: untyped; name: string) =
      fontconfig.field = cast[typeof(fontconfig.field)](library.symAddr(name))

      if fontconfig.field.isNil:
        return false

    let initialize = cast[proc (): cint {.cdecl.}](library.symAddr("FcInit"))

    if initialize.isNil or initialize() == 0:
      return false

    bindSymbol(createPattern, "FcPatternCreate")
    bindSymbol(destroyPattern, "FcPatternDestroy")
    bindSymbol(addCharset, "FcPatternAddCharSet")
    bindSymbol(createCharset, "FcCharSetCreate")
    bindSymbol(addCharacter, "FcCharSetAddChar")
    bindSymbol(destroyCharset, "FcCharSetDestroy")
    bindSymbol(createObjectSet, "FcObjectSetCreate")
    bindSymbol(addObject, "FcObjectSetAdd")
    bindSymbol(destroyObjectSet, "FcObjectSetDestroy")
    bindSymbol(listFonts, "FcFontList")
    bindSymbol(destroyFontSet, "FcFontSetDestroy")
    bindSymbol(getString, "FcPatternGetString")
    bindSymbol(getInteger, "FcPatternGetInteger")
    true


  proc loadFontconfig(): bool =
    if fontconfigTried:
      return fontconfig.loaded

    fontconfigTried = true
    let library = openFontconfig()

    if library.isNil:
      return false

    fontconfig.loaded = bindFontconfig(library)
    fontconfig.loaded


  proc listFontsWith(rune: Rune): ptr FontSet =
    let pattern = fontconfig.createPattern()
    let charset = fontconfig.createCharset()
    discard fontconfig.addCharacter(charset, rune.uint32)
    discard fontconfig.addCharset(pattern, "charset", charset)
    fontconfig.destroyCharset(charset)
    let objects = fontconfig.createObjectSet()

    for property in listedProperties:
      discard fontconfig.addObject(objects, property.cstring)

    result = fontconfig.listFonts(nil, pattern, objects)
    fontconfig.destroyObjectSet(objects)
    fontconfig.destroyPattern(pattern)


  proc stringOf(pattern: pointer; name: cstring): string =
    var value: cstring

    if fontconfig.getString(pattern, name, 0, addr value) == 0 and not value.isNil:
      result = $value


  proc integerOf(pattern: pointer; name: cstring; fallback: int): int =
    var value: cint

    if fontconfig.getInteger(pattern, name, 0, addr value) != 0:
      return fallback

    value.int


  proc readable(path, format: string; index: int): bool =
    path.len > 0 and path.splitFile.ext.toLowerAscii in readableExtensions and
      format in readableFormats and index shr 16 == 0


  proc preferenceOf(family: string; preferred: seq[string]): int =
    result = preferred.len

    for index, name in preferred:
      if cmpIgnoreCase(name, family) == 0:
        return index


  proc isSerif(family: string): bool =
    let lower = family.toLowerAscii

    for marker in serifMarkers:
      if marker in lower:
        return true


  proc rank(pattern: pointer; preferred: seq[string]; ranked: var seq[RankedFace]) =
    let path = pattern.stringOf("file")
    let index = pattern.integerOf("index", 0)

    if not readable(path, pattern.stringOf("fontformat"), index):
      return

    let family = pattern.stringOf("family")
    let lower = family.toLowerAscii
    let monospace = pattern.integerOf("spacing", 0) >= monospaceSpacing or "mono" in lower
    ranked.add (
      preference: family.preferenceOf(preferred),
      monospace: monospace.int,
      serif: family.isSerif.int,
      slanted: int(pattern.integerOf("slant", 0) != 0),
      weightDistance: abs(pattern.integerOf("weight", regularWeight) - regularWeight),
      emoji: int("emoji" in lower),
      family: family,
      path: path,
      index: index
    )


  proc systemCandidates*(rune: Rune; language: string): seq[SystemFace] =
    if not loadFontconfig():
      return

    let fonts = listFontsWith(rune)

    if fonts.isNil:
      return

    let preferred = familiesFor(language)
    var ranked: seq[RankedFace]

    for index in 0 ..< fonts.count:
      fonts.fonts[index].rank(preferred, ranked)

    fontconfig.destroyFontSet(fonts)
    ranked.sort()

    for face in ranked:
      result.add SystemFace(path: face.path, index: face.index)


{.pop.}
