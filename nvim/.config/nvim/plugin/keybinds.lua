-- Set leader key to space
Map("n", "<Space>", "<nop>")
G.mapleader = " "

-- Split control
Map("n", "<C-w>n", Cmd.new)
Map("n", "<C-w>v", Cmd.vnew)
Map("n", "<C-w>N", Cmd.split)
Map("n", "<C-w>V", Cmd.vsplit)

-- Tab control
Map("n", "tc", Cmd.tabnew)
Map("n", "tn", Cmd.tabnext)
Map("n", "tN", Cmd.tabprev)

-- Moving lines
-- ref: https://vim.fandom.com/wiki/Moving_lines_up_or_down#Mappings_to_move_lines
Map("n", "<A-j>", ":m .+1<CR>==")
Map("n", "<A-k>", ":m .-2<CR>==")

-- Clear search results with Enter
Map("n", "<leader><CR>", Cmd.nohlsearch)

-- Reload nvim config
Map("n", "<leader><C-r>", function()
	Cmd.source(vim.env.MYVIMRC)
	print("Reloaded " .. vim.env.MYVIMRC)
end)

-- Open terminal in a split
Map("n", "<leader>t", function()
	Cmd.vnew("term://%:p:h//bash")
end)
Map("n", "<leader>T", function()
	Cmd.new("term://%:p:h//bash")
end)

-- Return to normal mode in terminal with Ctrl+Esc
Map("t", "<C-Esc>", "<C-\\><C-n>")

-- Linter messages
Map("n", "<Tab>", vim.diagnostic.open_float)
Map("n", "<leader>l", vim.diagnostic.setloclist)
-- Show the message inline for the cursor's line only.
-- [d and ]d (built in) show the diagnostic they land on.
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

-- LSP keybinds missing from nvim's built-in gr* set (grr, gri, grt, grn, ...)
vim.api.nvim_create_autocmd("LspAttach", {
	pattern = "*",
	callback = function()
		Map("n", "grd", Lsp.buf.definition, { buffer = true })
		Map("n", "grD", Lsp.buf.declaration, { buffer = true })
		-- Same formatters as format-on-save (plugin-conform.lua)
		Map("n", "grf", require("conform").format, { buffer = true })
		Map("n", "grc", Lsp.buf.incoming_calls, { buffer = true })
		Map("n", "grC", Lsp.buf.outgoing_calls, { buffer = true })
		Map("n", "grs", Lsp.buf.workspace_symbol, { buffer = true })
	end,
})
