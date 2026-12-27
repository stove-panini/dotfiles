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

-- Pack helpers and nice things
local augroup_pack = AuGroup("pack", { clear = true })

-- Build a list of updated plugins
local updated_plugins = {}
AutoCmd("PackChanged", {
	group = augroup_pack,
	callback = function(args)
		if args.data.kind == "update" then
			table.insert(updated_plugins, args.data.spec.name)
		end
	end,
})

-- Commit the lockfile after closing the :packupdate confirmation buffer
AutoCmd("BufDelete", {
	group = augroup_pack,
	pattern = "nvim-pack://confirm*",
	callback = function()
		-- Confirm tab closed without writing: nothing to commit
		if #updated_plugins == 0 then
			return
		end

		local lockfile = vim.o.packlockfile
		local repo_dir = vim.fs.dirname(vim.uv.fs_realpath(lockfile))
		local message = "nvim pack: update " .. table.concat(updated_plugins, ", ")
		updated_plugins = {}

		local commit = vim.system({ "git", "commit", "-m", message, "--", lockfile }, { cwd = repo_dir }):wait()
		if commit.code ~= 0 then
			vim.notify("pack lockfile commit failed: " .. commit.stdout .. commit.stderr, vim.log.levels.ERROR)
		end
	end,
})

-- Notify when there are unused plugins
AutoCmd("VimEnter", {
	group = augroup_pack,
	callback = function()
		local all_plugins = vim.pack.get(nil, { info = false })
		local unused = {}
		for _, plugin in ipairs(all_plugins) do
			if not plugin.active then
				table.insert(unused, plugin.spec.name)
			end
		end

		if #unused == 0 then
			return
		end

		vim.notify("Unused plugins: " .. table.concat(unused, ", ") .. " (run :packdel ++all)")
	end,
})
