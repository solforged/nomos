-- Loaded automatically before plugins are instantiated.
-- LazyVim already sets sensible defaults (number, relativenumber, autoread,
-- clipboard, undofile, termguicolors).

vim.g.lazyvim_explorer = "neo-tree"

-- Treat mise and fnox manifests as project roots alongside LSP and VCS markers.
vim.g.root_spec = { "lsp", { ".git", "mise.toml", ".mise.toml", "fnox.toml", "lua" }, "cwd" }
