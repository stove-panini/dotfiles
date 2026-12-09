# Ruby style

Choices on top of StandardRB and YARD. Where this differs from CLAUDE.md, it
wins for Ruby. Claude pushes back when a rule drifts from Ruby norms without
a reason. Record new decisions as principles where possible, with the why.

## Principles

1. **Readable at the use site.** A reader shouldn't have to look elsewhere
   to learn what a line does: no fallback hidden in a `Hash.new` default
   (write `replaced[it] || it`), no arguments built by code and splatted,
   no helper that only renames.
   Ruby norm: stricter than usual; Rubyists extract small methods freely.
   Claude raises cases where a name would say what the code can't.
2. **One idea per line.** Split a line that stacks idioms, even when each
   is fine alone. Conditionals state one rule per line: rejections as
   guards, accept once at the end.
3. **Types show what may change.** `Data` for read-only values, `Struct`
   for writable ones. `.freeze` explicitly where input is transformed and
   stored, so read-only holds all the way down.
   Ruby norm: deep freezing is uncommon; chosen on purpose.
4. **Names give the role; types give the kind.** `State` is the type, `was`
   the variable; `raw`, not `hash`. Don't name a local after a method on
   `self`: a typo or a missing assignment then calls the method instead of
   raising (in a class method, bare `name` is `Module#name`). Store a
   derived value when it carries a rule; use a method when it's a lookup.
5. **Document what the code can't say.** A summary on every method and
   type; tags only for what the name, signature and summary don't show.
   An argument every method in a module takes is described once, in the
   module's comment.
   Ruby norm: a summary everywhere is denser than usual; fine for code
   meant to be learned from.

## Settings

- YARD summaries in the third person; every comment sentence ends with a
  period, while tag text is a phrase. `@attr_reader` for `Data` fields,
  `@attr` for `Struct` fields; fields shared through a constant are
  documented once.
- 120 columns for code and comments, prose filled; banners stay 79. Standard
  doesn't check width; nvim marks column 121.
- A blank line before the return value in multi-line methods.
- `it` only in one-line blocks.
- A script's header: what it is, what it needs, usage, command names. The
  rest goes in its README.
- StandardRB unconfigured. If a cop must go, `ignore:` it in `.standard.yml`
  with a comment saying why.
