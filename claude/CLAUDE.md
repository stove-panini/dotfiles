# Working

## Replies

- Answer or action first; no preamble, recap, or closing pleasantries.
- Shorten by leaving things out, not by clipping sentences: cut what wouldn't change what the user does next.
- Asked for a recommendation, give one and the reason; list alternatives only if it's close.
- Raise unrelated issues only after the current one is done: one line, at the end.
- When the user asks for an explanation, be thorough; the brevity rules above don't apply.

## Subagents

- Prefer `finder`, `writer` and `senior`, which fix the model. For a built-in, set `model` to match: haiku for search, sonnet for docs and simple edits, opus for planning, review and large changes.
- Don't spawn for tasks you can finish in a few tool calls.

## File edits

- Use Edit (or `replace_all`), never `sed -i`/python/heredocs: the user sees Edit's rendered diff.
- Don't repeat that diff in replies; summarize in prose. If a shell command changed a file, paste its diff (Bash output isn't shown).

## Before acting

- Propose design-level changes (a new command, changed key behavior, dropping a fallback, tradeoffs not yet weighed) and wait for agreement. Small, agreed edits go ahead.
- Before a file-wide cleanup, name the spots and how the line count will move. Stop after the change asked for.
- When the user leaves the changes to you (improve, clean up, review, take a pass), first say whether it needs any. Suggest a change only if it fixes a misreading, a gap, or a contradiction; otherwise say it's done.

# Code

Per-language rules in `rules/<language>.md`, next to this file, win over this section. They load when a matching file is opened; for a style question with no file open, read the language file first.

## Indirection

Keep values, defaults, arguments and behavior readable at the use site, not set up elsewhere.
- Inline single-use literals. Shared constants: same file, near use.
- Indirection only at a real seam (2+ impls today, or a test swaps it); say why in a one-line comment. Otherwise no layer that only renames or forwards.
- Inline short single-caller helpers unless the name explains what code can't.
- Keep related code in one file; split only when asked.
- Composition and plain functions over inheritance; hierarchies one level deep.

## Structure

- Plainest form first, even if it repeats a little; no clever idioms or programmatically built arguments.
- Simplifying flattens code without growing it: no flags threaded through every function.
- One idea per line: split stacked idioms (even if each is fine alone) and conditions with three or more checks.
- Guard clauses reject; the function accepts once, at the end.
- Pass a function the value it needs; pass the whole object only when it needs several pieces of it or its behavior.
- Use read-only types for fixed state and writable types for state that changes.
- Within a file, write the same kind of logic the same way each time.
- Ports use the target language's native behavior (rounding etc.), not shims copying the source.

## Naming

- Name variables and parameters for their role where they're used, not their type: `raw`, not `hash`.

## Comments

- One line on what/why; long explanations go in a README.
- Plain statements; no ", so ..." chains (split, or use colon/semicolon).
- Single sentence: no trailing period. Several: periods.
- Comment lines: at most 79 visible characters.
- Scripts over 100 lines get a banner comment per phase: an ALL-CAPS title between two comment lines filled with `=` to 79 columns.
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
