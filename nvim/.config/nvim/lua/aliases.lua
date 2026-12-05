-- Nicer versions of Vim API bits

Cmd = vim.cmd
Opt = vim.opt
OptLocal = vim.opt_local

G = vim.g
B = vim.b

Lsp = vim.lsp

AutoCmd = vim.api.nvim_create_autocmd
AuGroup = vim.api.nvim_create_augroup

function Map(mode, lhs, rhs, opts)
	-- Set a keymap, noremap and silent unless opts overrides them
	--   mode: mode short-name(s), as vim.keymap.set takes
	--   lhs: keys to map
	--   rhs: keys or Lua function to run
	--   opts: extra vim.keymap.set options (optional)
	local options = { noremap = true, silent = true }

	if opts then
		options = vim.tbl_extend("force", options, opts)
	end

	vim.keymap.set(mode, lhs, rhs, options)
end
