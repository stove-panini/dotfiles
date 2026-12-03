-- Filetype overrides: keys are Lua patterns matched against the whole path
vim.filetype.add({
	pattern = {
		[".*/ansible/.*/[^.].*%.yml"] = "yaml.ansible",
		[".*/ansible/.*/hosts"] = "ansible_hosts",
		[".*/manifests/.*%.pp"] = "puppet",
		[".*/pce/.*/.*%.asm"] = "wla_dx",
		[".*/pce/.*/.*%.inc"] = "wla_dx",
	},
})
