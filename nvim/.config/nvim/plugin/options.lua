-- Hide default modeline
Opt.showmode = false

-- Show line numbers
Opt.number = true

-- Highlight current line
Opt.cursorline = true

-- No line wrap
Opt.wrap = false

-- Use spaces
Opt.expandtab = true

-- Tab size
Opt.tabstop = 4

-- Indent operation (<< and >>) size
Opt.shiftwidth = 4

-- Show tabs and trailing spaces
Opt.list = true
Opt.listchars = { tab = "> ", trail = "-", extends = ">", precedes = "<", nbsp = "+" }

-- Keep context lines around the cursor when scrolling
Opt.scrolloff = 1
Opt.sidescrolloff = 2

-- Show "@@@" for a partly displayed last line
Opt.display:append("truncate")

-- Treat .sh files as bash: highlights $() and [[ ]] correctly
G.is_bash = 1

-- Search case-insensitive unless upper case chars are present
Opt.ignorecase = true
Opt.smartcase = true

-- :grep respects .gitignore and uses smart case, like fzf's :Rg
Opt.grepprg = "rg --vimgrep --smart-case"

-- All registers use system clipboard
Opt.clipboard:append("unnamedplus")

-- CursorHold after 250ms
Opt.updatetime = 250

-- Border on floating windows (LSP hover, signature help, diagnostics)
Opt.winborder = "rounded"

-- Direction of new splits
-- (:split and :new go below, :vsplit and :vnew go right)
Opt.splitbelow = true
Opt.splitright = true

-- Keep undo history across sessions
Opt.undofile = true

-- Disable netrw
G.loaded_netrwPlugin = 1
