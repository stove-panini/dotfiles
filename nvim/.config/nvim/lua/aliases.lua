-- Nicer versions of Vim API bits

Cmd = vim.cmd
Opt = vim.opt
OptLocal = vim.opt_local

G = vim.g

Lsp = vim.lsp

function AuGroup(name)
	-- Create an augroup, cleared so reloading the config doesn't stack
	-- autocmds; returns the id to share across several AutoCmd calls
	return vim.api.nvim_create_augroup(name, { clear = true })
end

function AutoCmd(event, opts)
	-- Create an autocmd; opts are vim.api.nvim_create_autocmd's, except
	-- opts.group may be a name: that makes a fresh cleared group for this
	-- autocmd alone (use AuGroup() to share one between several)
	local options = vim.tbl_extend("force", {}, opts)

	if type(options.group) == "string" then
		options.group = AuGroup(options.group)
	end

	vim.api.nvim_create_autocmd(event, options)
end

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
