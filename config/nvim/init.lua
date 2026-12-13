-- Ensure mise shims are on PATH before plugins or LSPs start, so non-login
-- launches and directory changes still resolve mise-managed tools.
local data_home = vim.env.XDG_DATA_HOME or (vim.uv.os_homedir() .. "/.local/share")
local mise_shims = data_home .. "/mise/shims"
if vim.uv.fs_stat(mise_shims) and not vim.tbl_contains(vim.split(vim.env.PATH or "", ":"), mise_shims) then
  vim.env.PATH = mise_shims .. ":" .. (vim.env.PATH or "")
end

-- Hook into Tern before plugins load, so its colors are in place when the colorscheme loads.
require("config.tern").setup()

-- Bootstrap lazy.nvim, LazyVim, and user plugins.
require("config.lazy")
