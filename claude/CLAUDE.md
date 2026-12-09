# Subagents

Use the user agents (they fix the model): `finder` (haiku) search/fetch; `writer` (sonnet) docs, simple edits; `senior` (opus) planning, review, large changes. Built-ins (Explore, Plan, general-purpose): set `model` to match. Never change the main session's model. Don't spawn for small tasks.

# File edits

- Use Edit (or `replace_all`), never `sed -i`/python/heredocs: the user sees Edit's rendered diff.
- Don't repeat that diff in replies; summarize in prose. If a shell command changed a file, paste its diff (Bash output isn't shown).

# Indirection

Keep values and behavior readable at the use site.
- Inline single-use literals. Shared constants: same file, near use.
- No pure rename/forward layers: pass-through wrappers, logic-free getters/setters, single-impl interfaces, single-type factories.
- Inline short single-caller helpers unless the name explains what code can't.
- Keep related code in one file; split only when asked or hard to navigate.
- Composition and plain functions over inheritance; hierarchies one level deep.
- Indirection only at a real seam (2+ impls today, or a test swaps it); say why in a one-line comment.

# Comments

- One line on what/why; long explanations go in a README.
- Plain statements; no ", so ..." chains (split, or use colon/semicolon).
- Single sentence: no trailing period. Several: periods.
- Every function opens with an action-phrased docstring ("Restore the pane from state", not "Return ..."). Mention the return value separately, only if name/signature/code don't make it obvious.
- Short functions: that one line. Longer: plus one line per argument.
- Long scripts: banner comment per phase (`# ====` lines around an ALL-CAPS title).
- Match the file's comment density; don't restore trimmed comments.
- No session context (hardware, what changed, decisions); use memory.

# Language styles

Per-language rules live in `styles/<language>.md` next to this file (e.g. `styles/ruby.md`). Read it before writing, reviewing or answering style questions in that language; where it differs from this file, it wins.

# Markdown diagrams

- Box-drawing chars (U+2500–U+257F) for lines and boxes.
- ASCII arrowheads `< > ^ v`, not Unicode.
- Arrows start at a box edge (`├ ┤ ┬ ┴`); the head sits just outside the target box, not on its border.
