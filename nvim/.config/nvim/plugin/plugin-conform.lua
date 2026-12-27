require("conform").setup({
	formatters_by_ft = {
		-- lua_ls's formatter would re-align trailing comments after stylua
		lua = { "stylua", lsp_format = "never" },
		python = { "ruff_fix", "ruff_format" },
		ruby = { "standardrb" },
		["*"] = { "trim_whitespace", "trim_newlines" },
	},

	-- A function, so the formatting can be followed by a callback
	format_on_save = function(bufnr)
		local options = {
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

	-- Using "last" rather than "fallback" since the "*" formatters would take
	-- precedence over the lang-specific formatters.
	default_format_opts = {
		lsp_format = "last",
	},
})
