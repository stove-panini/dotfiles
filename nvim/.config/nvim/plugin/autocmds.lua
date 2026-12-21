-- Terminal
local augroup_terminal = AuGroup("terminal", { clear = true })

local augroup_terminal_commands = {
	{
		event = { "TermOpen", "BufEnter" },
		pattern = "term://*",
		callback = function()
			Cmd.startinsert()
		end,
	},
	{
		event = "TermOpen",
		pattern = "*",
		callback = function()
			OptLocal.number = false
			OptLocal.relativenumber = false
			OptLocal.cursorline = false
		end,
	},
	{
		event = "TermClose",
		pattern = "*",
		callback = function()
			Cmd("bdelete!")
		end,
	},
}

for _, config in ipairs(augroup_terminal_commands) do
	AutoCmd(config.event, {
		group = augroup_terminal,
		pattern = config.pattern,
		callback = config.callback,
	})
end

-- Project root: cd to the nearest directory with .git above a file buffer
AutoCmd("BufEnter", {
	group = AuGroup("rooter", { clear = true }),
	pattern = "*",
	callback = function(args)
		if vim.bo[args.buf].buftype ~= "" then
			return
		end
		if vim.api.nvim_buf_get_name(args.buf) == "" then
			return
		end

		local root = vim.fs.root(args.buf, ".git")
		if not root then
			return
		end

		vim.fn.chdir(root)
	end,
})
