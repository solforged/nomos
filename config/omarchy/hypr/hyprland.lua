-- Managed by nomos via mise (thin entrypoint over Omarchy's live defaults).

-- Load Omarchy's Lua search path bootstrap.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Uncomment to drop Omarchy's preinstalled app/webapp shortcuts while keeping
-- window-manager and shell bindings:
-- omarchy_preinstalled_bindings = false

-- Load Omarchy's upstream defaults (NVIDIA, Quickshell, gestures, window rules, themes).
require("default.hypr.omarchy")

-- Load nomos and per-host overrides after Omarchy defaults so upstream updates stay intact.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
local function require_if_present(mod, filename)
  local file = io.open((os.getenv("HOME") or "") .. "/.config/hypr/" .. filename, "r")
  if file then
    file:close()
    require(mod)
  end
end

require_if_present("hypr.games", "games.lua")
require_if_present("hypr.summon", "summon.lua")
require("hypr.autostart")

-- Keep Omarchy dynamic toggles wired.
require("default.hypr.toggles")
