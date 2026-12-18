-- CapsLock / F13 app-summon leader for Omarchy/Hyprland.
-- Mirrors config/macos/hammerspoon/init.lua so macOS and Omarchy share muscle memory.

local APPS = {
  { name = "tern", key = "t", classes = { "so.stencil.tern" }, exec = { "tern" } },
  {
    name = "terminal",
    key = "T",
    classes = { "com.mitchellh.ghostty", "ghostty", "foot" },
    exec = { "ghostty", "xdg-terminal-exec" },
  },
  { name = "browser", key = "b", classes = { "brave-browser", "chromium" }, exec = { "omarchy-launch-browser" } },
  { name = "obsidian", key = "n", classes = { "md.obsidian.Obsidian", "obsidian" }, exec = { "obsidian" } },
  {
    name = "onepassword",
    key = "o",
    classes = { "com.onepassword.OnePassword", "1password" },
    exec = { "1password --force-device-scale-factor=1" },
    bring = true,
  },
  { name = "signal", key = "c", classes = { "signal" }, exec = { "signal-desktop" } },
  { name = "files", key = "f", classes = { "org.gnome.nautilus" }, exec = { "nautilus --new-window" }, bring = true },
  { name = "steam", key = "s", classes = { "steam" }, exec = { "steam" } },
}

-- code:66 is CapsLock (VoidSymbol under kb_options caps:none); code:191 is F13.
local LEADERS = {
  { key = "code:66", name = "CapsLock" },
  { key = "code:191", name = "F13" },
}
local SUBMAP = "summon"
local TIMEOUT_MS = 1000

local M = {}
local state = { seq = 0, return_to = {}, last = {} }
M.apps = APPS
M._state = state

local function app_matches(app, win)
  local cls = string.lower(win.class or "")
  local init_cls = string.lower(win.initial_class or "")
  for _, candidate in ipairs(app.classes) do
    local want = string.lower(candidate)
    if cls == want or init_cls == want then
      return true
    end
  end
  return false
end

local function find_app(name)
  for _, app in ipairs(APPS) do
    if app.name == name then
      return app
    end
  end
  return nil
end

local function is_special(win)
  return win.workspace ~= nil and string.sub(win.workspace.name or "", 1, 8) == "special:"
end

local function focus(address)
  local sel = "address:" .. address
  hl.dispatch(hl.dsp.focus({ window = sel }))
  local win = hl.get_window(sel)
  if win and win.floating then
    hl.dispatch(hl.dsp.window.alter_zorder({ window = sel, mode = "top" }))
  end
end

local function app_windows(app)
  local out = {}
  for _, win in ipairs(hl.get_windows({})) do
    if win.mapped and app_matches(app, win) then
      out[#out + 1] = win
    end
  end
  return out
end

local function best_window(app, wins)
  for _, win in ipairs(wins) do
    if win.address == state.last[app.name] then
      return win
    end
  end
  local mon, ws = hl.get_active_monitor(), hl.get_active_workspace()
  local best, best_score = nil, -1
  for _, win in ipairs(wins) do
    local score = 0
    if mon and win.monitor and win.monitor.name == mon.name then
      score = score + 1000
    end
    if ws and win.workspace and win.workspace.id == ws.id then
      score = score + 100
    end
    if not is_special(win) then
      score = score + 10
    end
    if score > best_score or (score == best_score and win.focus_history_id < best.focus_history_id) then
      best, best_score = win, score
    end
  end
  return best
end

local function launch(app)
  for _, cmd in ipairs(app.exec) do
    if o.cmd_present(string.match(cmd, "^%S+")) then
      hl.exec_cmd(o.launch(cmd))
      return
    end
  end
  hl.exec_cmd(o.notify("Summon: no launcher found for " .. app.name))
end

function M.summon(name)
  local app = find_app(name)
  if not app then
    return
  end
  local active = hl.get_active_window()
  if active and app_matches(app, active) then
    local back = state.return_to[app.name]
    if back and hl.get_window("address:" .. back) ~= nil then
      focus(back)
    end
    return
  end
  if active then
    state.return_to[app.name] = active.address
  end
  local wins = app_windows(app)
  if #wins == 0 then
    launch(app)
    return
  end
  local target = best_window(app, wins)
  state.last[app.name] = target.address
  local here = hl.get_active_workspace()
  local on_here = here and target.workspace and target.workspace.id == here.id
  if here and (app.bring and not on_here or is_special(target)) then
    hl.dispatch(
      hl.dsp.window.move({ window = "address:" .. target.address, workspace = tostring(here.id), follow = false })
    )
  end
  focus(target.address)
end

local function set_submap(name)
  hl.dispatch(hl.dsp.submap(name))
end

local function enter_summon()
  if hl.get_current_submap() == SUBMAP then
    set_submap("reset")
    return
  end
  set_submap(SUBMAP)
  state.seq = state.seq + 1
  local seq = state.seq
  hl.timer(function()
    if seq == state.seq and hl.get_current_submap() == SUBMAP then
      set_submap("reset")
    end
  end, { timeout = TIMEOUT_MS, type = "oneshot" })
end

local function key_spec(key)
  if string.match(key, "^%u$") then
    return "SHIFT + " .. string.lower(key)
  end
  return key
end

for _, leader in ipairs(LEADERS) do
  o.bind(leader.key, "Summon leader (" .. leader.name .. ")", enter_summon, { submap_universal = true })
end

hl.define_submap(SUBMAP, function()
  for _, app in ipairs(APPS) do
    o.bind(key_spec(app.key), "Summon " .. app.name, function()
      set_submap("reset")
      local ok, err = pcall(M.summon, app.name)
      if not ok then
        hl.exec_cmd(o.notify("Summon error: " .. tostring(err)))
      end
    end)
  end
  hl.bind("escape", hl.dsp.submap("reset"))
  hl.bind("CTRL + c", hl.dsp.submap("reset"))
end)

return M
