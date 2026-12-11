return {
  {
    "projekt0n/github-nvim-theme",
    name = "github-theme",
    main = "github-theme",
    lazy = false,
    priority = 1000,
    opts = {},
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = function()
        local target = vim.o.background == "light" and "github_light_default" or "github_dark_default"
        vim.cmd.colorscheme(target)
      end,
    },
  },
  -- Drop LazyVim's bundled colorschemes while GitHub Default is active.
  { "folke/tokyonight.nvim", enabled = false },
  { "catppuccin/nvim", enabled = false },
}
