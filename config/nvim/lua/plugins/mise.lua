-- Align LazyVim tooling with mise-managed project and global tools.
return {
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
