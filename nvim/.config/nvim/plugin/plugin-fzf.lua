-- Allow fzf window to be closed with Esc
-- nowait: don't wait to see if it's the global <Esc><Esc>
AutoCmd("FileType", {
	group = AuGroup("fzf_esc", { clear = true }),
	pattern = "fzf",
	callback = function()
		vim.keymap.set("t", "<Esc>", "<C-c>", { buffer = true, nowait = true })
	end,
})

-- Start at project root (the cwd; see autocmds.lua)
Map("n", "<leader>o", Cmd.Files)

-- Start in current directory
Map("n", "<leader>O", function()
	Cmd.Files(vim.fn.expand("%:p:h"))
end)

-- Start in ~/Projects
Map("n", "<leader>p", function()
	Cmd.Files(vim.fn.expand("~/Projects"))
end)

-- Loaded buffers
Map("n", "<leader>b", Cmd.Buffers)

-- Ripgrep
Map("n", "<leader>f", Cmd.Rg)

-- Keybinds for opening files from fzf window
G.fzf_action = {
	["ctrl-t"] = "tab split",
	["ctrl-x"] = "split",
	["ctrl-v"] = "vsplit",
}

-- Initialize configuration dictionary
G.fzf_vim = {}
