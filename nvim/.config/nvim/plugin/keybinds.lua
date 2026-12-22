-- Set leader key to space
Map("n", "<Space>", "<nop>")
G.mapleader = " "

-- New tab, next to the built-in <C-w>gt, <C-w>gT and <C-w>gf
Map("n", "<C-w>gn", Cmd.tabnew)

-- Open terminal in a split
Map("n", "<leader>t", function()
	Cmd.vnew("term://%:p:h//bash")
end)
Map("n", "<leader>T", function()
	Cmd.new("term://%:p:h//bash")
end)

-- Return to normal mode in terminal with Esc twice
Map("t", "<Esc><Esc>", "<C-\\><C-n>")

-- Reload config: init.lua, then plugin/*.lua (init.lua alone skips them).
-- Removed maps and options stay until restart.
Map("n", "<leader><C-r>", function()
	Cmd.source(vim.env.MYVIMRC)
	local config = vim.fn.stdpath("config")
	for _, file in ipairs(vim.fn.glob(config .. "/plugin/*.lua", false, true)) do
		Cmd.source(file)
	end
	-- Opt (:set) also overwrote this buffer's ftplugin values: rerun them
	vim.bo.filetype = vim.bo.filetype
	print("Reloaded " .. config)
end)

-- Linter messages
-- l/c like :l*/:c*: this buffer's to the loclist, all to quickfix
Map("n", "<leader>l", vim.diagnostic.setloclist)
Map("n", "<leader>c", vim.diagnostic.setqflist)
-- Show the message inline
-- [d and ]d (built in) show the diagnostic they land on
-- <C-w>d (built in) opens the float
vim.diagnostic.config({
	virtual_text = { current_line = true },
	jump = {
		on_jump = function(diagnostic, bufnr)
			if not diagnostic then
				return
			end
			vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
		end,
	},
})

-- fzf's ctrl-x/v/t in quickfix and loclist windows, built on the built-in
-- <C-w><CR> (open the entry in a new split)
AutoCmd("FileType", {
	group = AuGroup("quickfix_keybinds", { clear = true }),
	pattern = "qf",
	callback = function(args)
		Map("n", "<C-x>", "<C-w><CR>", { buffer = args.buf })
		Map("n", "<C-v>", "<C-w><CR><C-w>L", { buffer = args.buf })
		Map("n", "<C-t>", "<C-w><CR><C-w>T", { buffer = args.buf })
	end,
})

-- LSP keybinds missing from nvim's built-in gr* set (grr, gri, grt, grn, ...)
AutoCmd("LspAttach", {
	group = AuGroup("lsp_keybinds", { clear = true }),
	pattern = "*",
	callback = function(args)
		Map("n", "grd", Lsp.buf.definition, { buffer = args.buf })
		Map("n", "grD", Lsp.buf.declaration, { buffer = args.buf })
		-- Same formatters as format-on-save (plugin-conform.lua)
		Map("n", "grf", require("conform").format, { buffer = args.buf })
		Map("n", "grc", Lsp.buf.incoming_calls, { buffer = args.buf })
		Map("n", "grC", Lsp.buf.outgoing_calls, { buffer = args.buf })
		Map("n", "grs", Lsp.buf.workspace_symbol, { buffer = args.buf })
	end,
})
