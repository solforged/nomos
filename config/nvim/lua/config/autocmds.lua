-- Autocommands loaded on VeryLazy (on top of LazyVim defaults).

-- Track Neovim's native OSC 11 / DEC mode 2031 terminal background updates and
-- switch between GitHub Dark Default and GitHub Light Default automatically.
local function sync_github_colorscheme(bg)
  local target = bg == "light" and "github_light_default" or "github_dark_default"
  if vim.g.colors_name ~= target then
    pcall(vim.cmd.colorscheme, target)
  end
end

vim.api.nvim_create_autocmd("OptionSet", {
  group = vim.api.nvim_create_augroup("nomos_appearance", { clear = true }),
  pattern = "background",
  callback = function()
    sync_github_colorscheme(vim.v.option_new)
  end,
})

-- Reload buffers when external tools or coding agents modify files on disk.
vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
  group = vim.api.nvim_create_augroup("nomos_checktime", { clear = true }),
  callback = function()
    if vim.o.buftype ~= "nofile" then
      vim.cmd("silent! checktime")
    end
  end,
})
