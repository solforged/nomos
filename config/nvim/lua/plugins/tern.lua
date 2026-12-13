-- LazyVim changes for running inside Tern (see config/tern.lua): Tern's Files pane, toasts and
-- progress bar replace neo-tree, the notifier and noice's LSP progress, and the status line drops
-- what Tern's chrome already shows.
local tern = require("config.tern")
if not tern.active then
  return {}
end

return {
  -- `cond` rather than `enabled`, so sessions outside Tern keep it installed.
  { "nvim-neo-tree/neo-tree.nvim", cond = false },
  { "folke/snacks.nvim", opts = { notifier = { enabled = false } } },
  { "folke/noice.nvim", opts = { notify = { enabled = false }, lsp = { progress = { enabled = false } } } },
  {
    "akinsho/bufferline.nvim",
    opts = {
      -- Transparent like the rest of Neovim in Tern, rather than a solid strip above the buffer.
      highlights = function(defaults)
        local transparent = {}
        for name in pairs(defaults.highlights) do
          transparent[name] = { bg = "NONE" }
        end
        return transparent
      end,
    },
  },
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      opts.options.theme = tern.lualine_theme
      opts.options.section_separators = ""
      opts.options.component_separators = ""
      opts.sections.lualine_b = {} -- the branch: Tern's Branch widget shows it
      opts.sections.lualine_z = {} -- the clock
    end,
  },
}
