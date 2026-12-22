{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/math
import std/strutils

type
  Parser = object
    text: string
    index: int
    failed: bool


proc skipSpaces(parser: var Parser) =
  while parser.index < parser.text.len and parser.text[parser.index] in Whitespace:
    inc parser.index


proc peek(parser: var Parser): char =
  parser.skipSpaces()

  if parser.index < parser.text.len:
    return parser.text[parser.index]

  '\0'


proc accept(parser: var Parser; character: char): bool =
  if parser.peek() != character:
    return false

  inc parser.index
  true


proc fail(parser: var Parser): float64 =
  parser.failed = true
  NaN


proc skipDigits(parser: var Parser) =
  while parser.index < parser.text.len and parser.text[parser.index] in Digits:
    inc parser.index


proc skipExponent(parser: var Parser) =
  let start = parser.index

  if parser.index >= parser.text.len or parser.text[parser.index] notin {'e', 'E'}:
    return

  inc parser.index

  if parser.index < parser.text.len and parser.text[parser.index] in {'+', '-'}:
    inc parser.index

  if parser.index >= parser.text.len or parser.text[parser.index] notin Digits:
    parser.index = start
    return

  parser.skipDigits()


proc number(parser: var Parser): float64 =
  let start = parser.index
  parser.skipDigits()

  if parser.index < parser.text.len and parser.text[parser.index] == '.':
    inc parser.index
    parser.skipDigits()

  parser.skipExponent()
  let digits = parser.text[start ..< parser.index]

  try:
    parseFloat(digits)
  except ValueError:
    parser.fail()


proc name(parser: var Parser): string =
  while parser.index < parser.text.len and parser.text[parser.index] in IdentChars:
    result.add parser.text[parser.index].toLowerAscii
    inc parser.index


proc constant(parser: var Parser; name: string): float64 =
  case name
  of "pi": PI
  of "tau": TAU
  of "e": E
  else: parser.fail()


proc expression(parser: var Parser): float64


proc arguments(parser: var Parser): seq[float64] =
  if parser.accept(')'):
    return

  result.add parser.expression()

  while parser.accept(','):
    result.add parser.expression()

  if not parser.accept(')'):
    discard parser.fail()


proc unary(parser: var Parser; name: string; argument: float64): float64 =
  case name
  of "sqrt": sqrt(argument)
  of "abs": abs(argument)
  of "sin": sin(argument)
  of "cos": cos(argument)
  of "tan": tan(argument)
  of "asin": arcsin(argument)
  of "acos": arccos(argument)
  of "atan": arctan(argument)
  of "floor": floor(argument)
  of "ceil": ceil(argument)
  of "round": round(argument)
  of "ln": ln(argument)
  of "log": log10(argument)
  of "exp": exp(argument)
  of "deg": radToDeg(argument)
  of "rad": degToRad(argument)
  else: parser.fail()


proc binary(parser: var Parser; name: string; first, second: float64): float64 =
  case name
  of "min": min(first, second)
  of "max": max(first, second)
  of "pow": pow(first, second)
  of "atan2": arctan2(first, second)
  of "log": ln(first) / ln(second)
  else: parser.fail()


proc call(parser: var Parser; name: string): float64 =
  let values = parser.arguments()

  case values.len
  of 1: parser.unary(name, values[0])
  of 2: parser.binary(name, values[0], values[1])
  else: parser.fail()


proc named(parser: var Parser): float64 =
  let name = parser.name()

  if parser.accept('('):
    return parser.call(name)

  parser.constant(name)


proc primary(parser: var Parser): float64 =
  let next = parser.peek()

  if parser.accept('('):
    result = parser.expression()

    if not parser.accept(')'):
      return parser.fail()

    return

  if next in Digits or next == '.':
    return parser.number()

  if next in IdentStartChars:
    return parser.named()

  parser.fail()


proc signed(parser: var Parser): float64


proc power(parser: var Parser): float64 =
  result = parser.primary()

  if parser.accept('^'):
    result = pow(result, parser.signed())


proc signed(parser: var Parser): float64 =
  if parser.accept('-'):
    return -parser.signed()

  if parser.accept('+'):
    return parser.signed()

  parser.power()


proc term(parser: var Parser): float64 =
  result = parser.signed()

  while not parser.failed:
    if parser.accept('*'):
      result *= parser.signed()
    elif parser.accept('/'):
      result /= parser.signed()
    elif parser.accept('%'):
      result = floorMod(result, parser.signed())
    else:
      return


proc expression(parser: var Parser): float64 =
  result = parser.term()

  while not parser.failed:
    if parser.accept('+'):
      result += parser.term()
    elif parser.accept('-'):
      result -= parser.term()
    else:
      return


proc evaluate*(text: string; value: var float64): bool =
  var parser = Parser(text: text)
  let evaluated = parser.expression()
  parser.skipSpaces()

  if parser.failed or parser.index < text.len or evaluated.classify in {fcNan, fcInf, fcNegInf}:
    return false

  value = evaluated
  true


{.pop.}
