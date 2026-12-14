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
   is fine alone. Rejections as guards, accept once at the end. Split a
   condition when its rules are involved; two short checks may share a
   line (`return unless main.include?(id) && main.size > 1`).
3. **Types show what may change.** `Data` for read-only values, `Struct`
   for writable ones. `.freeze` explicitly where input is transformed and
   stored, so read-only holds all the way down.
   Ruby norm: deep freezing is uncommon; chosen on purpose.
4. **Names give the role; types give the kind.** `State` is the type, `was`
   the variable; `raw`, not `hash`. Don't name a local after a method on
   `self`: a typo or a missing assignment then calls the method instead of
   raising (in a class method, bare `name` is `Module#name`). Store a
   derived value when it carries a rule; use a method when it's a lookup.
   When keywords build a `Data` or `Struct`, a value the method built is a
   local named after its field and passed as shorthand (`main:`); a value
   passed through untouched is read where it's used (`ratio:
   input.was.ratio`).
   A method takes only what it uses, each parameter named for its role
   there: `stack(id, main, aux)`, not `stack(input, out)`.
5. **Document what the code can't say.** A summary on every method and
   type; tags only for what the name, signature and summary don't show.
   An argument every method in a module takes is described once, in the
   module's comment.
   Ruby norm: a summary everywhere is denser than usual; fine for code
   meant to be learned from.
6. **One form per kind of logic.** The same logic is written the same way
   throughout a file. Operators over methods that do the same job: `a & b`,
   not `a.select { b.include?(it) }`; `x || default`, not `fetch(:key,
   default)`, which also misses a `null` from JSON. A block only when no
   operator does the job. A two-way value is a ternary, or `if`/`else` when
   either side is long or involved; "this or nil" may be a trailing
   `if`/`unless`.
   Ruby norm: Rubyists mix forms freely. Operators are methods in Ruby
   (`a & b` calls `a.&(b)`), so this stays object-style.

## Settings

- YARD summaries in the third person; every comment sentence ends with a
  period, while tag text is a phrase. `@attr_reader` for `Data` fields,
  `@attr` for `Struct` fields; fields shared through a constant are
  documented once.
- 120 columns for code and comments, prose filled; banners stay 79. Standard
  doesn't check width; nvim marks column 121.
- A blank line before the return value in multi-line methods.
- A blank line after `end`, unless the next line closes or continues the
  enclosing code (`end`, `else`, `elsif`, `when`, `rescue`, `ensure`).
- `it` only in one-line blocks.
- A script's header: what it is, what it needs, usage, command names. The
  rest goes in its README.
- StandardRB unconfigured. If a cop must go, `ignore:` it in `.standard.yml`
  with a comment saying why.
