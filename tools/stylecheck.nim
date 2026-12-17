import std/algorithm
import std/os
import std/strutils
from std/unicode import runeLen


type
  Finding = object
    path: string
    line: int
    rule: string

  Source = object
    path: string
    raw: seq[string]
    code: seq[string]
    comments: seq[bool]

  LinePredicate = proc (line: string): bool {.nimcall.}


const
  lineLimit = 120
  nestingLimit = 2
  controlWords = ["if", "when", "for", "while", "case", "block", "try"]
  branchWords = ["elif", "else", "of", "except", "finally"]
  routineWords = ["proc", "func", "template", "macro", "iterator", "method", "converter"]
  shaderControlWords = ["if", "for", "while", "switch"]
  sourceExtensions = [".nim", ".vert", ".frag", ".glsl"]
  defaultRoots = ["src", "examples", "tools"]
  nestingRule = "nested deeper than 2 levels"
  blankBeforeRule = "missing blank line before control structure"
  blankAfterRule = "missing blank line after code body"


proc isBlank(line: string): bool =
  line.strip.len == 0


proc indentation(line: string): int =
  line.len - line.strip(trailing = false).len


proc isIdentifier(character: char): bool =
  character.isAlphaNumeric or character == '_'


proc firstWord(line: string): string =
  for character in line.strip(trailing = false):
    if not character.isIdentifier:
      return

    result.add character


proc containsWord(line, word: string): bool =
  var start = line.find(word)

  while start >= 0:
    let finish = start + word.len
    let boundedBefore = start == 0 or not line[start - 1].isIdentifier
    let boundedAfter = finish >= line.len or not line[finish].isIdentifier

    if boundedBefore and boundedAfter:
      return true

    start = line.find(word, start + 1)


proc skipString(line: string; start: int): int =
  result = start + 1

  while result < line.len and line[result] != '"':
    if line[result] == '\\':
      inc result

    inc result

  inc result


proc skipCharacter(line: string; start: int): int =
  if start + 2 < line.len and line[start + 2] == '\'':
    return start + 3

  if start + 1 < line.len and line[start + 1] == '\\':
    return max(line.find('\'', start + 2) + 1, start + 1)

  start + 1


proc tripleEnd(line: string; index: int; triple: var bool): int =
  let close = line.find("\"\"\"", index)

  if close < 0:
    return line.len

  triple = false
  close + 3


proc segment(line: string; index: int; triple: var bool): tuple[text: string, next: int] =
  if triple:
    return ("\"\"", line.tripleEnd(index, triple))

  if line.continuesWith("\"\"\"", index):
    triple = true
    return ("", index + 3)

  case line[index]
  of '"': ("\"\"", line.skipString(index))
  of '\'': ("c", line.skipCharacter(index))
  of '#': ("#", line.len)
  else: ($line[index], index + 1)


proc stripLine(line: string; triple: var bool): string =
  var index = 0

  while index < line.len:
    let (text, next) = line.segment(index, triple)
    result.add text
    index = next


proc nimSource(path: string): Source =
  result = Source(path: path, raw: path.readFile.split('\n'))
  var triple = false

  for line in result.raw:
    let stripped = line.stripLine(triple)
    let commentStart = stripped.find('#')
    let code = if commentStart >= 0: stripped[0 ..< commentStart] else: stripped
    result.comments.add commentStart >= 0
    result.code.add code.strip(leading = false)


proc shaderSource(path: string): Source =
  result = Source(path: path, raw: path.readFile.split('\n'))

  for line in result.raw:
    let directive = line.strip.startsWith("#")
    let code = if directive: "" else: line.strip(leading = false)
    result.comments.add "//" in line or "/*" in line
    result.code.add code


proc finding(source: Source; index: int; rule: string): Finding =
  Finding(path: source.path, line: index + 1, rule: rule)


proc checkLongLines(source: Source; findings: var seq[Finding]) =
  for index, line in source.raw:
    if line.runeLen > lineLimit:
      findings.add source.finding(index, "line longer than " & $lineLimit & " characters")


proc checkComments(source: Source; findings: var seq[Finding]) =
  for index, comment in source.comments:
    if comment:
      findings.add source.finding(index, "comment")


proc checkContinue(source: Source; findings: var seq[Finding]) =
  for index, line in source.code:
    if line.containsWord("continue"):
      findings.add source.finding(index, "continue in loop")


proc opensControl(line: string): bool =
  let word = line.firstWord

  if word == "case":
    return ':' notin line

  word in controlWords and line.endsWith(":")


proc trackNesting(source: Source; index: int; openers: var seq[int]; findings: var seq[Finding]) =
  let line = source.code[index]

  if line.isBlank:
    return

  while openers.len > 0 and openers[^1] >= line.indentation:
    discard openers.pop()

  if line.firstWord in routineWords:
    openers.setLen(0)

  if not line.opensControl:
    return

  openers.add line.indentation

  if openers.len > nestingLimit:
    findings.add source.finding(index, nestingRule)


proc checkNimNesting(source: Source; findings: var seq[Finding]) =
  var openers: seq[int]

  for index in 0 ..< source.code.len:
    source.trackNesting(index, openers, findings)


proc isControlStart(line: string): bool =
  let word = line.firstWord

  if word == "case":
    return ':' notin line

  if word == "if" and "else:" in line:
    return false

  word in controlWords


proc startsBody(line: string): bool =
  let word = line.firstWord
  word in controlWords or word in branchWords or line.endsWith(":") or line.endsWith("=")


proc checkBlankBeforeControl(source: Source; findings: var seq[Finding]) =
  for index in 1 ..< source.code.len:
    let line = source.code[index]
    let previous = source.code[index - 1]

    if line.isControlStart and not previous.isBlank and not previous.startsBody:
      findings.add source.finding(index, blankBeforeRule)


proc bodyOpener(source: Source; index: int): string =
  let indentation = source.code[index].indentation
  var previous = index - 1

  while previous >= 0 and (source.code[previous].isBlank or source.code[previous].indentation > indentation):
    dec previous

  if previous >= 0 and source.code[previous].indentation == indentation:
    result = source.code[previous]


proc opensBody(line: string): bool =
  let word = line.firstWord

  if word in controlWords or word in branchWords:
    return true

  line.endsWith(":") and word notin routineWords and word != "type"


proc closesBody(source: Source; index: int): bool =
  let line = source.code[index]
  let previous = source.code[index - 1]

  if line.isBlank or previous.isBlank or previous.indentation <= line.indentation:
    return false

  if line.firstWord in branchWords or line.strip[0] in {')', ']', '}'}:
    return false

  source.bodyOpener(index).opensBody


proc checkBlankAfterBody(source: Source; findings: var seq[Finding]) =
  for index in 1 ..< source.code.len:
    if source.closesBody(index):
      findings.add source.finding(index, blankAfterRule)


proc blankLinesBefore(source: Source; index: int): int =
  var previous = index - 1

  while previous >= 0 and source.code[previous].isBlank:
    inc result
    dec previous


proc startsItem(line: string): bool =
  not line.isBlank and line.indentation == 0 and line[0] notin {')', ']', '}'}


proc isNimRoutine(line: string): bool =
  line.startsItem and line.firstWord in routineWords


proc isShaderFunction(line: string): bool =
  line.startsItem and '(' in line and line.endsWith("{")


proc checkSpacing(source: Source; isRoutine, isItem: LinePredicate; findings: var seq[Finding]) =
  var seenItem = false

  for index, line in source.code:
    if line.isRoutine and seenItem and source.blankLinesBefore(index) != 2:
      findings.add source.finding(index, "not exactly two blank lines before declaration")

    seenItem = seenItem or line.isItem


proc checkTypeSections(source: Source; findings: var seq[Finding]) =
  var sections: seq[int]

  for index, line in source.code:
    if line.indentation == 0 and line.firstWord == "type":
      sections.add index

  if sections.len < 2:
    return

  for index in sections:
    findings.add source.finding(index, "type declarations not grouped")


proc hasInlineRule(line: string): bool =
  let start = line.find("rule(")
  let bounded = start == 0 or start > 0 and not line[start - 1].isIdentifier
  let bracket = line.find('[', max(start, 0))
  bounded and bracket >= 0 and line[bracket + 1 .. ^1].strip.len > 0


proc checkInlineRules(source: Source; findings: var seq[Finding]) =
  for index, line in source.code:
    if line.hasInlineRule:
      findings.add source.finding(index, "style rule properties not one per line")


proc checkNim(source: Source; findings: var seq[Finding]) =
  source.checkNimNesting(findings)
  source.checkBlankBeforeControl(findings)
  source.checkBlankAfterBody(findings)
  source.checkSpacing(isNimRoutine, startsItem, findings)
  source.checkTypeSections(findings)
  source.checkInlineRules(findings)


proc checkShaderNesting(source: Source; findings: var seq[Finding]) =
  var depth = 0

  for index, line in source.code:
    if line.firstWord in shaderControlWords and depth > nestingLimit:
      findings.add source.finding(index, nestingRule)

    depth += line.count('{') - line.count('}')


proc checkShaderBlankBeforeControl(source: Source; findings: var seq[Finding]) =
  for index in 1 ..< source.code.len:
    let line = source.code[index]
    let previous = source.code[index - 1]

    if line.firstWord in shaderControlWords and not previous.isBlank and not previous.endsWith("{"):
      findings.add source.finding(index, blankBeforeRule)


proc followsClosedBody(next: string): bool =
  let stripped = next.strip
  stripped.len > 0 and not stripped.startsWith("}") and not stripped.startsWith("else")


proc checkShaderBodies(source: Source; findings: var seq[Finding]) =
  var depth = 0

  for index in 0 ..< source.code.len - 1:
    let line = source.code[index]
    depth += line.count('{') - line.count('}')

    if line.strip == "}" and depth > 0 and source.code[index + 1].followsClosedBody:
      findings.add source.finding(index + 1, blankAfterRule)


proc checkShader(source: Source; findings: var seq[Finding]) =
  source.checkShaderNesting(findings)
  source.checkShaderBlankBeforeControl(findings)
  source.checkShaderBodies(findings)
  source.checkSpacing(isShaderFunction, isShaderFunction, findings)


proc check(path: string): seq[Finding] =
  let shader = path.splitFile.ext != ".nim"
  let source = if shader: path.shaderSource else: path.nimSource
  source.checkLongLines(result)
  source.checkComments(result)
  source.checkContinue(result)

  if shader:
    source.checkShader(result)
  else:
    source.checkNim(result)


proc sourceFilesIn(root: string): seq[string] =
  for path in walkDirRec(root):
    if path.splitFile.ext in sourceExtensions:
      result.add path


proc sourceFiles(roots: seq[string]): seq[string] =
  for root in roots:
    if root.fileExists:
      result.add root
    else:
      result.add root.sourceFilesIn

  result.sort()


proc main() =
  let roots = if paramCount() > 0: commandLineParams() else: @defaultRoots
  var findings: seq[Finding]

  for path in roots.sourceFiles:
    findings.add path.check

  for finding in findings:
    echo finding.path, ":", finding.line, ": ", finding.rule

  if findings.len > 0:
    echo findings.len, " findings"
    quit(QuitFailure)


main()
