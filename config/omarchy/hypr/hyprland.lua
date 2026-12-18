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
local games_cfg = io.open((os.getenv("HOME") or "") .. "/.config/hypr/games.lua", "r")
if games_cfg then
  games_cfg:close()
  require("hypr.games")
end
require("hypr.autostart")

-- Keep Omarchy dynamic toggles wired.
require("default.hypr.toggles")
