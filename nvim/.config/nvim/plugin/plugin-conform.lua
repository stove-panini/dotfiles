require("conform").setup({
	formatters_by_ft = {
		lua = { "stylua" },
		python = { "ruff_fix", "ruff_format" },
		ruby = { "standardrb" },
		["*"] = { "trim_whitespace", "trim_newlines" },
	},

	-- A function, so the formatting can be followed by a callback
	format_on_save = function(bufnr)
		local options = {
			lsp_format = "last",
			timeout_ms = 2000,
		}

		-- Semantic tokens go stale when a formatter shifts lines
		local refresh_tokens = function(err, did_edit)
			if not err and did_edit then
				Lsp.semantic_tokens.force_refresh(bufnr)
			end
		end

		return options, refresh_tokens
	end,

	default_format_opts = {
		lsp_format = "fallback",
	},
})
