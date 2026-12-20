dotfiles
========
Configs for my MacOS terminal environment.

---

Two things here: configs and a package installer script.

Each top-level directory is a [GNU Stow](https://www.gnu.org/software/stow/) package that gets linked into `$HOME`:

| Package    | Contents                                                                         |
|------------|----------------------------------------------------------------------------------|
| `bash/`    | `.bash_profile`, `.bashrc`, and the `.bashrc.d/` drop-ins (aliases, options, prompt) |
| `claude/`  | Claude Code `CLAUDE.md`, subagents and language rules, stowed into `~/.claude-personal` and `~/.claude-work` |
| `ghostty/` | Ghostty terminal config                                                          |
| `mimi/`    | mimi window manager config and tiling layouts                                    |
| `misc/`    | `.gitconfig`, `.gitignore_global`, `.shellcheckrc`, `.gemrc`, `.crawlrc` (Dungeon Crawl) |
| `nvim/`    | Neovim config                                                                    |
| `skhd/`    | skhd.zig hotkeys (mostly mimi actions)                                           |

The `deploy.sh` script places the configs and installs packages: `brew bundle` for everything in the [Brewfile](Brewfile), then `npm` (language servers), `uv tool` (Python tools), and `gem`. Run it from the repo root. Everything can be quickly upgraded by running `./deploy.sh upgrade`.

Setup
-----
1. Run `./deploy.sh`. A fresh Mac only has bash 3.2; the script installs Homebrew and a current bash, adds it to `/etc/shells`, and makes it your login shell. It asks for your password for `sudo` and `chsh`.
2. Open a new terminal. The prompt needs bash 5.1 or newer (associative arrays and an array-valued `PROMPT_COMMAND`).

Stow refuses to overwrite existing files. If `~/.bashrc` or another target already exists, move it aside first. Alternatively run `stow --adopt -t ~ <package>` and review what it pulled into the repo with `git diff`.

Notes
-----
### Bash prompt
The script for setting the bash prompt (bash/.bashrc.d/[99-prompt.sh](bash/.bashrc.d/99-prompt.sh)) uses a modular system of info blocks configured with the associative array `${PROMPT_CONFIG[@]}`. An example is found in [10-options.sh](bash/.bashrc.d/10-options.sh).

The order of the blocks are set with numerical keys (`[0]=user`, `[1]=host`, etc) and the blocks themselves are configured with keys like `[host_style]="blue bold"` and `[time_format]="+%T"`.

A newline is inserted every 10 positions, so `[0]=user [1]=host [2]=path [10]=icon` would put user, host, and path on the first line and icon ($) on the second.

### Neovim
Plugins are managed with Neovim's built-in `vim.pack`. The plugin list is in `init.lua`, each plugin's settings are in `plugin/plugin-*.lua`, and `nvim-pack-lock.json` pins their revisions. Missing plugins install on startup; `deploy.sh` runs a headless `nvim` to do it. Update with `:packupdate` (`:w` to accept), and remove a plugin by deleting its line, restarting, and running `:packdel <name>`.

- `plugin/lsp.lua` enables the language servers. They are installed by the Brewfile and the `npm_pkgs` list in `deploy.sh`.
- `plugin/plugin-conform.lua` formats on save with stylua, ruff or standardrb, falling back to the language server.
- `ftdetect/user.lua` maps path patterns to filetypes.
- `after/ftplugin/<filetype>.lua` holds per-filetype settings such as indentation.

### Tools installed elsewhere
`kubectl` comes from Podman Desktop rather than Homebrew.
