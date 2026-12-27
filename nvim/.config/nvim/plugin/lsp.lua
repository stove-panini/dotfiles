-- Language servers; conform formats on save (plugin-conform.lua)
local servers = {
	ansiblels = {},
	-- basedpyright checks types and navigates; ruff lints and formats
	basedpyright = {
		settings = {
			basedpyright = {
				-- same checks as plain pyright
				analysis = { typeCheckingMode = "standard" },
				-- ruff already sorts imports
				disableOrganizeImports = true,
			},
		},
	},
	bashls = {},
	gopls = {},
	lua_ls = {},
	-- standardrb lints and formats Ruby; ruby_lsp only navigates
	ruby_lsp = {
		init_options = { formatter = "none", linters = {} },
	},
	ruff = {},
	rust_analyzer = {},
	standardrb = {},
	terraformls = {},
	vimls = {},
	yamlls = {},
}

-- Additional capabilities from cmp, for every server
Lsp.config("*", { capabilities = require("cmp_nvim_lsp").default_capabilities() })

for server, config in pairs(servers) do
	Lsp.config(server, config)
	Lsp.enable(server)
end
