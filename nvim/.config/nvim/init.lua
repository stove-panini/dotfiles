local vim = vim

-- Load short aliases for vim API
require("aliases")

local function gh(repo)
	return "https://github.com/" .. repo
end

-- Plugin List (revisions pinned in nvim-pack-lock.json)
-------------------------------------------------------------------------------
vim.pack.add({
	-- ui
	gh("lewis6991/gitsigns.nvim"),
	gh("nvim-lualine/lualine.nvim"),
	gh("srcery-colors/srcery-vim"),

	-- utils
	gh("junegunn/fzf.vim"), -- fzf wrapper for vim integration
	gh("tpope/vim-repeat"), -- plugin-aware "."
	gh("tpope/vim-rsi"), -- readline keybinds for insert and command mode
	gh("tpope/vim-surround"), -- add surroundings in pairs (), {}. "", etc.
	gh("tpope/vim-unimpaired"), -- paired [ and ] maps, e.g. ]e/[e move lines

	-- lsp configs & completion engine & sources
	gh("neovim/nvim-lspconfig"), -- default configs for various language servers
	gh("hrsh7th/nvim-cmp"), -- the completion engine
	gh("hrsh7th/cmp-nvim-lsp"), -- cmp source: nvim's language server client
	gh("hrsh7th/cmp-buffer"), -- cmp source: words in open buffers
	gh("hrsh7th/cmp-path"), -- cmp source: filesystem path

	-- syntax
	gh("rodjek/vim-puppet"),
	gh("stevearc/conform.nvim"), -- formatter configuration
})

-- fzf's vim plugin (fzf#run), shipped with the Homebrew binary
Opt.runtimepath:append("/opt/homebrew/opt/fzf")
-------------------------------------------------------------------------------

vim.g.srcery_italic = 1
vim.cmd("silent! colorscheme srcery")
