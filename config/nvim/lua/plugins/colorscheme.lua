local default_colorscheme = "orrery"

local function load_colorscheme()
  local name = vim.g.colors_name
  if name ~= "orrery" and name ~= "solforge" then
    name = default_colorscheme
  end
  if not pcall(vim.cmd.colorscheme, name) then
    vim.cmd.colorscheme("habamax")
  end
end

return {
  {
    "LazyVim/LazyVim",
    init = function()
      -- Re-apply the active colorscheme when the terminal flips dark/light.
      vim.api.nvim_create_autocmd("OptionSet", {
        group = vim.api.nvim_create_augroup("nomos_appearance", { clear = true }),
        pattern = "background",
        callback = load_colorscheme,
      })
    end,
    opts = {
      colorscheme = load_colorscheme,
    },
  },
  -- Drop LazyVim's bundled colorschemes while Orrery/Solforge are active.
  { "folke/tokyonight.nvim", enabled = false },
  { "catppuccin/nvim", enabled = false },
}
