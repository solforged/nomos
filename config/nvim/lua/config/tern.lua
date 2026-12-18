-- Tern integration, active when Tern draws this Neovim.
--
-- Neovim takes its interface colors from Tern's theme and hands Tern what Tern already draws:
-- the tab title, the Files pane's folder, notifications, LSP progress, and whether closing the
-- pane would lose work. The Orrery/Solforge colorscheme keeps syntax; Tern's matching CSS themes
-- (linked by `modules/apps/solforge-theme`) give its own code views the same colors. Tern's `nomos-nvim` plugin
-- (config/tern/plugins/nomos-nvim) types `:TernOpen` here to open files the user opens in Tern,
-- and shows Neovim's notifications as toasts.
local M = {}

-- Tern sets TERM_PROGRAM. A multiplexer in between replaces it, and would swallow these sequences;
-- so would the terminal of an outer Neovim, which sets NVIM.
M.active = vim.env.TERM_PROGRAM == "tern" and vim.env.NVIM == nil and vim.api.nvim_ui_send ~= nil

-- Set in panes of this machine's session daemon, where Tern's nomos-nvim plugin runs: only there does
-- Neovim report its status and register its pane (both below).
local daemon_pane = vim.env.TERN_PANE ~= nil
local daemon_toasts = daemon_pane

local function send(seq)
  vim.api.nvim_ui_send(seq)
end

local function has_ui()
  return #vim.api.nvim_list_uis() > 0
end

--- Linear blend of two "#rrggbb" colors, `t` of the way from `a` to `b`.
function M.mix(a, b, t)
  local out = {}
  for i = 2, 6, 2 do
    local x, y = tonumber(a:sub(i, i + 1), 16), tonumber(b:sub(i, i + 1), 16)
    out[#out + 1] = math.floor(x + (y - x) * t + 0.5)
  end
  return ("#%02x%02x%02x"):format(unpack(out))
end
local mix = M.mix

-- Theme ----------------------------------------------------------------------------------------

---@class tern.Palette
---@field ansi string[] ANSI colors 0-15 (1-based)
---@field fg string
---@field bg string
---@field cursor string Tern's accent

---@type tern.Palette?
local palette
---@type tern.Palette?
local pending
local cache_file = vim.fn.stdpath("state") .. "/tern-palette.json"
---@type table<"dark"|"light", tern.Palette>
local cache = {}

--- The palette Tern last reported, or nil before the first answer (and outside Tern).
function M.palette()
  return palette
end

-- "rgb:r/g/b" components of 1-4 hex digits each, as XParseColor writes them.
local function to_hex(r, g, b)
  local function byte(s)
    return math.floor(tonumber(s, 16) / (16 ^ #s - 1) * 255 + 0.5)
  end
  return ("#%02x%02x%02x"):format(byte(r), byte(g), byte(b))
end

local function appearance(color)
  local r, g, b = tonumber(color:sub(2, 3), 16), tonumber(color:sub(4, 5), 16), tonumber(color:sub(6, 7), 16)
  return 0.2126 * r + 0.7152 * g + 0.0722 * b < 128 and "dark" or "light"
end

local function load_cache()
  local ok, lines = pcall(vim.fn.readfile, cache_file)
  local decoded, data = pcall(vim.json.decode, ok and table.concat(lines, "\n") or "")
  cache = decoded and type(data) == "table" and data or {}
end

-- Ask Tern for its theme: ANSI 0-15 (OSC 4), foreground (10), background (11) and cursor (12).
local function query()
  pending = { ansi = {} }
  local parts = {}
  for i = 0, 15 do
    parts[#parts + 1] = ("\27]4;%d;?\27\\"):format(i)
  end
  send(table.concat(parts) .. "\27]10;?\27\\\27]11;?\27\\\27]12;?\27\\")
end

local function complete(p)
  for i = 1, 16 do
    if not p.ansi[i] then
      return false
    end
  end
  return p.fg and p.bg and p.cursor
end

-- Store a full answer and let every ColorScheme listener (the overlay below, lualine, plugins)
-- redraw with it. The Orrery/Solforge colorscheme stays loaded underneath.
local function commit(p)
  if vim.deep_equal(palette, p) then
    return
  end
  palette = p
  cache[appearance(p.bg)] = p
  pcall(vim.fn.writefile, { vim.json.encode(cache) }, cache_file)
  vim.api.nvim_exec_autocmds("ColorScheme", { pattern = vim.g.colors_name or "", modeline = false })
end

local function on_term_response(ev)
  local seq = type(ev.data) == "table" and ev.data.sequence or nil
  if not pending or not seq then
    return
  end
  local index, r, g, b = seq:match("^\27%]4;(%d+);rgb:(%x+)/(%x+)/(%x+)")
  if index then
    pending.ansi[tonumber(index) + 1] = to_hex(r, g, b)
  else
    local code
    code, r, g, b = seq:match("^\27%](1[012]);rgb:(%x+)/(%x+)/(%x+)")
    if not code then
      return
    end
    pending[({ ["10"] = "fg", ["11"] = "bg", ["12"] = "cursor" })[code]] = to_hex(r, g, b)
  end
  if complete(pending) then
    local p = pending
    pending = nil
    vim.schedule(function()
      commit(p)
    end)
  end
end

-- Interface colors from Tern, laid over whatever colorscheme is loaded. Surfaces stay transparent
-- where Tern draws the background (its opacity included) and are raised like Tern's cards where
-- Neovim floats something; selection and the current line number take Tern's accent.
local function overlay()
  local p = palette
  if not p then
    return
  end
  local bg, fg, accent, ansi = p.bg, p.fg, p.cursor, p.ansi
  local raised, rule, muted, faint = mix(bg, fg, 0.06), mix(bg, fg, 0.14), mix(bg, fg, 0.7), mix(bg, fg, 0.38)
  local function set(name, spec)
    vim.api.nvim_set_hl(0, name, spec)
  end
  set("Normal", { fg = fg })
  set("NormalNC", { fg = fg })
  set("NormalFloat", { fg = fg, bg = raised })
  set("FloatBorder", { fg = rule, bg = raised })
  set("FloatTitle", { fg = fg, bg = raised, bold = true })
  set("FloatFooter", { fg = faint, bg = raised })
  set("Pmenu", { fg = fg, bg = raised })
  set("PmenuSel", { bg = mix(bg, accent, 0.28) })
  set("PmenuSbar", { bg = raised })
  set("PmenuThumb", { bg = rule })
  set("CursorLine", { bg = mix(bg, fg, 0.045) })
  set("CursorLineNr", { fg = accent, bold = true })
  set("LineNr", { fg = faint })
  set("SignColumn", {})
  set("FoldColumn", { fg = faint })
  set("Visual", { bg = mix(bg, accent, 0.28) })
  set("StatusLine", { fg = muted })
  set("StatusLineNC", { fg = faint })
  set("WinBar", { fg = muted, bold = true })
  set("WinBarNC", { fg = faint })
  set("WinSeparator", { fg = rule })
  -- The tabline's base: bufferline's transparent groups are drawn over it.
  set("TabLine", { fg = faint })
  set("TabLineFill", {})
  set("TabLineSel", { fg = fg, bold = true })
  -- Diagnostics in Tern's ANSI hues, underlined with colored undercurls (Tern draws both).
  for name, index in pairs({ Error = 1, Warn = 3, Info = 4, Hint = 6, Ok = 2 }) do
    local color = ansi[index + 1]
    set("Diagnostic" .. name, { fg = color })
    set("DiagnosticSign" .. name, { fg = color })
    set("DiagnosticUnderline" .. name, { undercurl = true, sp = color })
    set("DiagnosticVirtualText" .. name, { fg = color, bg = mix(bg, color, 0.1) })
  end
  set("SnacksIndent", { fg = mix(bg, fg, 0.08) })
  set("SnacksIndentScope", { fg = mix(bg, fg, 0.22) })
end

--- A flat lualine theme from Tern's palette: the mode as colored text, no chips.
function M.lualine_theme()
  local p = palette
  if not p then
    return "auto"
  end
  local muted, faint = mix(p.bg, p.fg, 0.6), mix(p.bg, p.fg, 0.38)
  local function mode(color)
    return {
      a = { fg = color, bg = "NONE", gui = "bold" },
      b = { fg = muted, bg = "NONE" },
      c = { fg = muted, bg = "NONE" },
    }
  end
  return {
    normal = mode(p.cursor),
    insert = mode(p.ansi[3]),
    visual = mode(p.ansi[6]),
    replace = mode(p.ansi[2]),
    command = mode(p.ansi[4]),
    terminal = mode(p.ansi[7]),
    inactive = { a = { fg = faint, bg = "NONE" }, b = { fg = faint, bg = "NONE" }, c = { fg = faint, bg = "NONE" } },
  }
end

-- Program status (OSC 7501) ----------------------------------------------------------------------
-- The root record says whether closing the pane would lose work: Tern asks before closing only
-- while it says `working`. A child record carries LSP progress, which Tern draws as the pane's
-- progress bar. The root goes last, so the latest report is always the one about losing work.

local progress = {} ---@type table<string, {client: string, title: string?, message: string?, percentage: integer?, at: integer}>
local reported = {}
local status_timer = nil

local function b64(text)
  return vim.base64.encode((text:gsub("%c", " ")))
end

local function root_status()
  local unsaved, running = 0, 0
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local buftype = vim.bo[buf].buftype
    if vim.bo[buf].modified and (buftype == "" or buftype == "acwrite") then
      unsaved = unsaved + 1
    elseif buftype == "terminal" and vim.fn.jobwait({ vim.bo[buf].channel }, 0)[1] == -1 then
      running = running + 1
    end
  end
  if unsaved + running == 0 then
    return "state=idle:app=nvim"
  end
  local parts = {}
  if unsaved > 0 then
    parts[#parts + 1] = ("%d unsaved %s"):format(unsaved, unsaved == 1 and "buffer" or "buffers")
  end
  if running > 0 then
    parts[#parts + 1] = ("%d running %s"):format(running, running == 1 and "terminal" or "terminals")
  end
  return "state=working:app=nvim:msg=" .. b64(table.concat(parts, ", "))
end

local function lsp_status()
  local latest
  for _, item in pairs(progress) do
    if not latest or item.at > latest.at then
      latest = item
    end
  end
  if not latest then
    return reported.lsp and "state=clear:id=lsp" or nil
  end
  local msg = vim.trim(("%s %s"):format(latest.title or "", latest.message or ""))
  local fields = ("state=working:id=lsp:app=nvim:title=%s:msg=%s"):format(b64(latest.client), b64(msg))
  if latest.percentage then
    fields = fields .. (":progress=%d"):format(math.max(0, math.min(100, latest.percentage)))
  end
  return fields
end

local function report_status()
  status_timer = nil
  if not has_ui() or not daemon_pane then
    return
  end
  local lsp, root = lsp_status(), root_status()
  if lsp ~= reported.lsp or root ~= reported.root then
    send((lsp and ("\27]7501;%s\27\\"):format(lsp) or "") .. ("\27]7501;%s\27\\"):format(root))
    reported.lsp = lsp ~= "state=clear:id=lsp" and lsp or nil
    reported.root = root
  end
end

-- LSP servers report progress many times a second; coalesce to one report per 100 ms.
local function schedule_status()
  if not status_timer then
    status_timer = vim.defer_fn(report_status, 100)
  end
end

local function on_lsp_progress(ev)
  local params = ev.data.params
  local value = params.value
  local key = ("%d:%s"):format(ev.data.client_id, tostring(params.token))
  if value.kind == "end" then
    progress[key] = nil
  else
    local previous = progress[key] or {}
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    progress[key] = {
      client = client and client.name or "LSP",
      title = value.title or previous.title,
      message = value.message or previous.message,
      percentage = value.percentage or previous.percentage,
      at = vim.uv.now(),
    }
  end
  schedule_status()
end

-- Notifications ------------------------------------------------------------------------------------
-- Tern hides OSC alerts from a program that reports its status, so in a pane of this machine's
-- session daemon, where Neovim reports status, Tern's nomos-nvim plugin shows them as toasts: Neovim
-- queues each in a file and asks the plugin, through `tern ctl`, to show the queue. Elsewhere (over
-- ssh) they go out as OSC 777, which Tern shows as toasts and keeps in its Notification Center.

local original_notify = vim.notify
local last_by_id = {}
local toast_dir = vim.fn.stdpath("state") .. "/tern-notify/"
local toast_timer = nil

local function show_toasts()
  toast_timer = nil
  local cmd = { vim.env.TERN_EXE or "tern", "ctl", "plugins", "run", "plugin.nomos-nvim.notify" }
  vim.system(cmd, { text = true }, function(result)
    if result.code == 0 and (result.stdout or ""):find('"ok":true', 1, true) then
      return
    end
    -- The plugin isn't loaded here: show the queue, and what follows, with Neovim's own notify.
    vim.schedule(function()
      daemon_toasts = false
      for _, file in ipairs(vim.fn.glob(toast_dir .. vim.env.TERN_PANE .. "-*.json", false, true)) do
        local ok, toast = pcall(vim.json.decode, table.concat(vim.fn.readfile(file), "\n"))
        os.remove(file)
        if ok then
          original_notify(toast.body, toast.level == "error" and vim.log.levels.ERROR or vim.log.levels.INFO, {
            title = toast.title,
          })
        end
      end
    end)
  end)
end

local function queue_toast(level, title, body)
  vim.fn.mkdir(toast_dir, "p")
  local file = toast_dir .. ("%s-%020d.json"):format(vim.env.TERN_PANE, vim.uv.hrtime())
  vim.fn.writefile({ vim.json.encode({ level = level, title = title, body = body }) }, file)
  toast_timer = toast_timer or vim.defer_fn(show_toasts, 30)
end

function M.notify(msg, level, opts)
  opts = opts or {}
  level = level or vim.log.levels.INFO
  if not has_ui() then
    return original_notify(msg, level, opts)
  end
  if level < vim.log.levels.INFO then
    return
  end
  -- Notifications that update in place (an id) would become a toast per update.
  if opts.id ~= nil and level < vim.log.levels.ERROR then
    local id, now = tostring(opts.id), vim.uv.now()
    if last_by_id[id] and now - last_by_id[id] < 1000 then
      return
    end
    last_by_id[id] = now
  end
  local title = opts.title or "Neovim"
  if level >= vim.log.levels.ERROR then
    title = title .. " error"
  elseif level >= vim.log.levels.WARN then
    title = title .. " warning"
  end
  local body = tostring(msg):gsub("%s*\n%s*", " · "):gsub("%c", " "):sub(1, 1024)
  if daemon_toasts then
    queue_toast(level >= vim.log.levels.ERROR and "error" or "info", title, body)
  else
    send(("\27]777;notify;%s;%s\7"):format(title:gsub("[%c;]", " "), body))
  end
end

-- Tern's Files pane and inbox (through `tern ctl`, which reaches the window showing this pane) ----

local function ctl(args, on_reply)
  vim.system(vim.list_extend({ vim.env.TERN_EXE or "tern", "ctl" }, args), { text = true }, function(result)
    local decoded, reply = pcall(vim.json.decode, result.stdout or "")
    vim.schedule(function()
      if result.code ~= 0 or not decoded or type(reply) ~= "table" or not reply.ok then
        local reason = decoded and type(reply) == "table" and reply.error or vim.trim(result.stderr or "")
        vim.notify(("tern ctl %s: %s"):format(table.concat(args, " "), reason), vim.log.levels.WARN)
      elseif on_reply then
        on_reply(reply)
      end
    end)
  end)
end

--- Show the current buffer's file (or the working directory) in Tern's Files pane.
function M.reveal()
  local path = vim.api.nvim_buf_get_name(0)
  path = vim.fs.normalize(path ~= "" and path or vim.fn.getcwd())
  ctl({ "files", "show" }, function()
    ctl({ "state" }, function(state)
      local root = state.files and state.files.root
      local rel = root and vim.fs.relpath(root, path)
      if not rel then
        vim.notify(("%s is outside the Files pane's folder %s"):format(path, root or "?"), vim.log.levels.WARN)
      elseif rel ~= "." then
        ctl({ "files", "reveal", '"' .. rel:gsub('[\\"]', "\\%0") .. '"' })
      end
    end)
  end)
end

--- Open `path` (at `line`/`col` when given) in a normal window, leaving pickers and other floats.
function M.open(path, line, col)
  local function normal(win)
    return vim.api.nvim_win_get_config(win).relative == "" and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ""
  end
  if not normal(vim.api.nvim_get_current_win()) then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if normal(win) then
        vim.api.nvim_set_current_win(win)
        break
      end
    end
  end
  vim.cmd.drop(vim.fn.fnameescape(path))
  if line then
    pcall(vim.api.nvim_win_set_cursor, 0, { line, math.max((col or 1) - 1, 0) })
    vim.cmd("normal! zz")
  end
end

-- Pane registry: Tern's nomos-nvim plugin types `:TernOpen` only into panes listed here, by the
-- pane id Tern gives the pane's programs, so it never types into another program.

local registry = vim.env.TERN_PANE and (vim.fn.stdpath("state") .. "/tern-panes/" .. vim.env.TERN_PANE)

local function register()
  if registry then
    vim.fn.mkdir(vim.fs.dirname(registry), "p")
    vim.fn.writefile({ tostring(vim.fn.getpid()) }, registry)
  end
end

local function unregister()
  if registry then
    os.remove(registry)
  end
end

-- Setup --------------------------------------------------------------------------------------------

local function report_cwd()
  local path = vim.fn.getcwd():gsub("[^%w/%._~-]", function(c)
    return ("%%%02X"):format(c:byte())
  end)
  send(("\27]7;file://%s%s\27\\"):format(vim.uv.os_gethostname(), path))
end

local function keymaps()
  local map = function(lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { desc = desc })
  end
  map("<leader>e", function()
    ctl({ "files", "toggle" })
  end, "Files Pane (Tern)")
  map("<leader>E", function()
    ctl({ "files", "focus" })
  end, "Focus Files Pane (Tern)")
  map("<leader>fe", M.reveal, "Reveal in Files Pane (Tern)")
  map("<leader>n", function()
    ctl({ "inbox" })
  end, "Notification Center (Tern)")
end

--- Runs from init.lua before plugins load, so the overlay is in place when the colorscheme loads.
function M.setup()
  if not M.active then
    return
  end
  load_cache()
  palette = cache[vim.o.background]

  vim.o.title = true
  vim.o.titlestring = "%t%( %M%)"
  vim.notify = M.notify

  -- Tern lets programs copy (OSC 52) but never read the clipboard, so over ssh paste from the
  -- unnamed register instead of waiting on a reply that never comes.
  if vim.env.SSH_TTY then
    local osc52 = require("vim.ui.clipboard.osc52")
    local function paste()
      return { vim.fn.split(vim.fn.getreg(""), "\n"), vim.fn.getregtype("") }
    end
    vim.g.clipboard = {
      name = "Tern (OSC 52 copy)",
      copy = { ["+"] = osc52.copy("+"), ["*"] = osc52.copy("*") },
      paste = { ["+"] = paste, ["*"] = paste },
    }
  end

  vim.api.nvim_create_user_command("TernOpen", function(cmd)
    -- Typed by Tern's nomos-nvim plugin as `:TernOpen LINE COL PATH` (0 for no position).
    local line, col, path = cmd.args:match("^(%d+) (%d+) (.+)$")
    if not path then
      return vim.notify("usage: TernOpen LINE COL PATH", vim.log.levels.ERROR)
    end
    vim.fn.histdel(":", -1)
    M.open(path, tonumber(line) > 0 and tonumber(line) or nil, tonumber(col) > 0 and tonumber(col) or nil)
  end, { nargs = "+", desc = "Open a file Tern asked to open" })

  local group = vim.api.nvim_create_augroup("nomos_tern", { clear = true })
  local function on(event, callback, opts)
    vim.api.nvim_create_autocmd(event, vim.tbl_extend("force", { group = group, callback = callback }, opts or {}))
  end
  on("ColorScheme", overlay)
  on("TermResponse", on_term_response)
  -- Registered before colorscheme.lua's handler, so the cached palette for the new appearance is in
  -- place when it reloads the colorscheme for the new background.
  on("OptionSet", function()
    palette = cache[vim.o.background] or palette
    query()
  end, { pattern = "background" })
  on({ "UIEnter", "VimResume" }, function()
    query()
    report_cwd()
    register()
    reported = {}
    schedule_status()
  end)
  on("VimSuspend", unregister)
  -- Catches a theme picked in Tern without an appearance change.
  on("FocusGained", query)
  on("DirChanged", report_cwd)
  on("OptionSet", schedule_status, { pattern = "modified" })
  on({ "BufDelete", "TermOpen", "TermClose" }, schedule_status)
  on("LspProgress", on_lsp_progress)
  on("VimLeavePre", function()
    unregister()
    send("\27]7501;state=clear\27\\")
  end)
  on("User", keymaps, { pattern = "VeryLazy", once = true })
end

return M
