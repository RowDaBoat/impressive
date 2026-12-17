# Impressive
## Project
`impressive` is a styled UI library for Nim. Immediate/retained hybrid, renderer and window agnostic.

- Author: RowDaBoat, Arkl1te
- Issues are tracked as IIPs (Impressive Issue Prompts) in the `issues` directory.
- The roadmap is tracked in the `roadmap.md` file.
- `IIP 0` outlines how to write IIPs.

Changes must be localized to the task we're focusing on, any extra change outside of our current focus will only generate friction.
Answers must be technical and honest.


## Code style
- These guidelines are valid for both nim and shader code, when applicable.
- Run `nimble stylecheck` before finishing a change; it reports offenders of the mechanical rules below as `file:line: rule`.
- Semantic naming over comments, avoid comments unless absolutely necessary.
- Break lines greater than 120 characters, lines are broken on characters like: `: , ( [`
- Never-nester principle: max 1-2 nesting levels; extract methods instead.
- No `continue` in loops; extract the loop's body to it's own `proc` and use early returns.
- `camelCase` for procs/variables, `PascalCase` for types.
- Use a blank line before each control structure that is not preceded by another control structure.
- Use a blank line after each code body.
- Use two blank lines between proc declarations.
- Group type declarations.
- No need to group const, let, and var declarations.
- Use named variables to avoid too much inlining.
- Full words for variable names (no abbreviations).
- Functions should do one thing.
- Commit messages: brief, intention-focused.
- Style rules should be broken down, using one line per property.
  ```
  rule(buttonClass and tabButton and selected, [
    background accentColor,
    textColor white,
    hover [
      background accentHover
    ]
  ]),
  ```


## Markdown style
- Two blank lines before titles.
- Text on immediate next line after a title.
