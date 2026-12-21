---
paths:
  - "**/*.rb"
---

# Ruby style

StandardRB + YARD, plus these choices; overrides CLAUDE.md for Ruby. Push back when a rule drifts from Ruby norms without a reason ("Norm:" marks known, deliberate departures).

## Principles

Builds on CLAUDE.md Indirection, Structure, Naming and Comments.

- **Readable over terse.** At most three chained blocks on a line; a longer chain goes one call per line, or names its intermediate values. Extract a method only when its name says what the code can't. Norm: Rubyists chain and extract freely; deliberate.
- **Types.** `Data` read-only, `Struct` writable. `.freeze` where input is transformed and stored, so read-only holds all the way down. Norm: deep freezing is uncommon; deliberate.
- **Names.**
  - Never name a local after a method on `self`: a typo or missing assignment silently calls the method (in a class method, bare `name` is `Module#name`).
  - Keyword-building a `Data`/`Struct`: a value the method computed is a local named for its field, passed as shorthand (`width:`); a pass-through value is read inline (`height: opts.height`).
- **Docs.** YARD summary on every method and type; tags only for what name, signature and summary don't show. Norm: denser than usual; deliberate.
- **Two-way value:** ternary, or `if`/`else` when a side is long; "this or nil" may be a trailing `if`/`unless`. Norm: Rubyists mix forms.

## Settings

- YARD summaries in third person. Comment sentences end with a period; tag text is a phrase. `@attr_reader` for `Data` fields, `@attr` for `Struct`; fields shared through a constant documented once.
- 120 columns for code and comments, prose filled; banners stay 79.
- Blank line before the return value in multi-line methods.
- Blank line after `end`, unless the next line is `end`/`else`/`elsif`/`when`/`rescue`/`ensure` or continues the enclosing expression.
- `it` only in one-line blocks.
- Script header: what it is, what it needs, usage. The rest goes in a README.
- StandardRB unconfigured. To drop a cop, `ignore:` it in `.standard.yml` with a comment saying why. A size/complexity cop that would force a split gets dropped, not obeyed or tuned to fit one file.
