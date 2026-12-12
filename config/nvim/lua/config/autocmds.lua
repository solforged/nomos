-- Autocommands loaded on VeryLazy (on top of LazyVim defaults).

-- Reload buffers when external tools or coding agents modify files on disk.
vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
  group = vim.api.nvim_create_augroup("nomos_checktime", { clear = true }),
  callback = function()
    if vim.o.buftype ~= "nofile" then
      vim.cmd("silent! checktime")
    end
  end,
})
