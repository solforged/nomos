-- Align LazyVim tooling with mise-managed project and global tools.
return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        mise = {
          mason = false,
          cmd = { "mise", "lsp" },
          filetypes = { "toml" },
          root_markers = { "mise.toml", ".mise.toml", "miserc.toml", ".git" },
          -- Leave TOML formatting to the existing formatter.
          init_options = { formatting = false },
        },
      },
    },
  },
  -- Append Mason's bin directory instead of prepending it so tools pinned in a
  -- repo's mise.toml (ruff, stylua, shfmt, taplo, rust-analyzer, etc.) win over
  -- Mason's global copies, while Mason still fills in missing servers.
  {
    "mason-org/mason.nvim",
    opts = {
      PATH = "append",
    },
  },
}
