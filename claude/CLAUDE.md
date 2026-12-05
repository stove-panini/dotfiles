# Model routing for subagents

When delegating work to a subagent (Agent tool), use the user-level agents in the config dir's `agents/`, which fix the model:
- `finder` (haiku): file searching and information fetching.
- `writer` (sonnet): documentation and simple code changes.
- `senior` (opus): planning, code review, and large-scale code changes.

If a built-in agent is used instead (Explore, Plan, general-purpose), set `model` explicitly to match the same split.

This applies only when spawning a subagent. The main session's model is chosen by the user with `/model`; don't change it. Don't spawn subagents for small tasks just to route them.

# File edits

Change files with the Edit tool (Read the file first if needed), never with `sed -i`, `python`, heredocs or other shell commands, so the user sees the diff rendered. For several similar changes, use several Edit calls (or `replace_all`). The Edit tool's rendered diff is the user's view of the change: don't repeat it in the reply text or in a code block. Summarize in prose instead. Only when a shell command changed a file, paste the resulting diff in the reply text, since Bash output isn't reliably shown to the user.

# Code comments

- Keep comments short: one line on what or why. Put longer explanations in a README.
- Write plain statements. Don't chain clauses with ", so ..."; split into two sentences or use a colon or semicolon.
- Open every function body with a docstring or comment: what it does and returns (one line if those are the same), then one line per argument.
- Mark the phases of a long script with banner comments (`# ====` lines around an all-caps title).
- When editing a file, match its current comment density; don't restore comments the user trimmed.
- Only write comments that stay useful to a future reader of the file. Leave out context from the current session (which hardware, what changed, what was decided); put that in memory if it matters.
