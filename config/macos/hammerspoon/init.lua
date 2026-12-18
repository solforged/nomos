-- CapsLock (mapped to F13 by launchd hidutil) app-summon leader for macOS.
-- Mirrors config/omarchy/hypr/summon.lua so macOS and Omarchy share muscle memory.

local APPS = {
  { name = "tern", key = "t", apps = { "Tern" } },
  { name = "terminal", key = "T", apps = { "Herdr", "Ghostty", "Terminal" } },
  { name = "browser", key = "b", apps = { "Brave Browser" } },
  { name = "obsidian", key = "n", apps = { "Obsidian" } },
  { name = "onepassword", key = "o", apps = { "1Password" } },
  { name = "signal", key = "c", apps = { "Signal" } },
  { name = "files", key = "f", apps = { "Finder" } },
  { name = "steam", key = "s", apps = { "Steam" } },
}

local TIMEOUT_SECONDS = 1.0
local return_to = {}
local timer = nil

local function stop_timer()
  if timer then
    timer:stop()
    timer = nil
  end
end

local function app_matches(entry, app)
  if not app then
    return false
  end
  local name = app:name()
  for _, candidate in ipairs(entry.apps) do
    if name == candidate then
      return true
    end
  end
  return false
end

local function app_bundle_exists(name)
  if name == "Finder" then
    return true
  end
  local home = os.getenv("HOME") or ""
  for _, dir in ipairs({ "/Applications", "/System/Applications", home .. "/Applications" }) do
    if hs.fs.attributes(dir .. "/" .. name .. ".app") then
      return true
    end
  end
  return false
end

local function summon(entry)
  local front = hs.application.frontmostApplication()
  if app_matches(entry, front) then
    local prev_pid = return_to[entry.name]
    local prev = prev_pid and hs.application.applicationForPID(prev_pid) or nil
    if prev and prev:isRunning() then
      prev:activate()
    end
    return
  end

  if front then
    return_to[entry.name] = front:pid()
  end

  for _, candidate in ipairs(entry.apps) do
    local running = hs.application.find(candidate, true)
    if running then
      running:activate()
      return
    end
  end

  for _, candidate in ipairs(entry.apps) do
    if app_bundle_exists(candidate) and hs.application.launchOrFocus(candidate) then
      return
    end
  end

  hs.alert.show("Summon: no app found for " .. entry.name)
end

local modal = hs.hotkey.modal.new({}, "f13")

function modal:entered()
  stop_timer()
  timer = hs.timer.doAfter(TIMEOUT_SECONDS, function()
    modal:exit()
  end)
end

function modal:exited()
  stop_timer()
end

modal:bind({}, "f13", function()
  modal:exit()
end)
modal:bind({}, "escape", function()
  modal:exit()
end)
modal:bind({ "ctrl" }, "c", function()
  modal:exit()
end)

for _, entry in ipairs(APPS) do
  local mods = entry.key:match("^%u$") and { "shift" } or {}
  local key = entry.key:lower()
  modal:bind(mods, key, function()
    modal:exit()
    summon(entry)
  end)
end
