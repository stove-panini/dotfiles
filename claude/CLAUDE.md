# Working

## Subagents

- Use the user agents (they fix the model):
  - `finder` (haiku) search/fetch
  - `writer` (sonnet) docs, simple edits
  - `senior` (opus) planning, review, large changes.
- Built-ins (Explore, Plan, general-purpose): set `model` to match.
- Never change the main session's model.
- Don't spawn for small tasks.

## File edits

- Use Edit (or `replace_all`), never `sed -i`/python/heredocs: the user sees Edit's rendered diff.
- Don't repeat that diff in replies; summarize in prose. If a shell command changed a file, paste its diff (Bash output isn't shown).

## Before acting

- Propose design-level changes (a new command, changed key behavior, dropping a fallback, tradeoffs not yet weighed) and wait for agreement. Small, agreed edits go ahead.
- Before a file-wide cleanup, name the spots and how the line count will move. Stop after the change asked for.
- Asked to improve or restructure something, first say whether it needs it. If changes would only be sideways moves, say it's done.

# Code

Per-language rules live in `rules/<language>.md` next to this file (e.g. `rules/ruby.md`) and win over this section; they load when a matching file is opened. For a style question with no file open, read the language file first.

## Indirection

Keep values and behavior readable at the use site.
- Inline single-use literals. Shared constants: same file, near use.
- No pure rename/forward layers: pass-through wrappers, logic-free getters/setters, single-impl interfaces, single-type factories.
- Inline short single-caller helpers unless the name explains what code can't.
- Keep related code in one file; split only when asked or hard to navigate.
- Composition and plain functions over inheritance; hierarchies one level deep.
- Indirection only at a real seam (2+ impls today, or a test swaps it); say why in a one-line comment.
- Show defaults and arguments where they're used, not set up elsewhere.
- Linter size/complexity limits that force splits: disable the cop, don't split the code or fit its max to one file.

## Structure

- Plainest form first, even if it repeats a little; no clever idioms or programmatically built arguments.
- Simplifying flattens code without growing it: no flags threaded through every function.
- One idea per line:
  - Split a line that stacks idioms, even if each is fine alone.
  - Split involved conditions; two short checks may share a line.
- Guard clauses reject; the function accepts once, at the end.
- Pass a function the value it needs, not the object holding it. Pass the whole object when the function needs several pieces of it or its behavior.
- Use read-only types for fixed state and writable types for state that changes.
- Use one form per kind of logic within a file: the most direct one that fits.
- Ports use the target language's native behavior (rounding etc.), not shims copying the source.

## Naming

- Name variables for their role, not their type: `raw`, not `hash`.
- Name parameters for their role in that function.

## Comments

- One line on what/why; long explanations go in a README.
- Plain statements; no ", so ..." chains (split, or use colon/semicolon).
- Single sentence: no trailing period. Several: periods.
- 80 columns including the newline: at most 79 visible characters.
- Every function opens with a docstring saying what it does ("Fetch the user's config"). Mention the return value separately, only if name/signature/code don't make it obvious.
- Short functions: that one line. Longer: plus one line per argument.
- If every function in a file takes the same argument, describe it once in the file's header comment.
- Long scripts: banner comment per phase (`# ====` lines, 79 wide, around an ALL-CAPS title).
- Match the file's comment density; don't restore trimmed comments.
- No session context (hardware, what changed, decisions); use memory.

# Prose

- American spelling in everything new (comments, docs, commits, names mirroring upstream); keep existing British identifiers.
- Markdown: no hard line breaks inside a paragraph or list item; the editor reflows long lines.
- Style guides and rule files: only what Claude needs for context. Add an example only when the rule is unclear without one.

## Markdown diagrams

- Box-drawing chars (U+2500–U+257F) for lines and boxes.
- ASCII arrowheads `< > ^ v`, not Unicode.
- Arrows start at a box edge (`├ ┤ ┬ ┴`); the head sits just outside the target box, not on its border.
