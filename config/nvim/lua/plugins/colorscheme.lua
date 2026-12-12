local function sync_github_colorscheme(background)
  local target = background == "light" and "github_light_default" or "github_dark_default"
  if vim.g.colors_name ~= target then
    vim.cmd.colorscheme(target)
  end
end

return {
  {
    "projekt0n/github-nvim-theme",
    name = "github-theme",
    main = "github-theme",
    lazy = false,
    priority = 1000,
    opts = { options = { transparent = true } },
    init = function()
      -- Neovim updates 'background' when the terminal reports a change.
      vim.api.nvim_create_autocmd("OptionSet", {
        group = vim.api.nvim_create_augroup("nomos_appearance", { clear = true }),
        pattern = "background",
        callback = function()
          sync_github_colorscheme(vim.v.option_new)
        end,
      })
    end,
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = function()
        sync_github_colorscheme(vim.o.background)
      end,
    },
  },
  -- Drop LazyVim's bundled colorschemes while GitHub Default is active.
  { "folke/tokyonight.nvim", enabled = false },
  { "catppuccin/nvim", enabled = false },
}
