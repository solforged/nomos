--!strict
-- nomos Neovim bridge, window half, the Tern side of config/nvim/lua/config/tern.lua.
--
-- Opening files: a file the user opens in Tern (a double click in the Files pane, Open file…, a
-- file link, a drop) opens in the Neovim running in the focused tab instead of a file block. Neovim
-- registers its pane under `<state>/nvim/tern-panes/<pane id>` and defines `:TernOpen`, which this
-- types into that pane after Ctrl+\ Ctrl+N, the keys that reach Normal mode from any mode.
--
-- Toasts: Tern hides OSC alerts from a program that reports its status (OSC 7501), as Neovim does,
-- so Neovim queues its notifications under `<state>/nvim/tern-notify/` and runs the hidden
-- `plugin.nomos-nvim.notify` action through `tern ctl` to have them shown.
--
-- Left to Tern: `tern open` (origin "cli"), because EDITOR='tern open --wait' waits on a file
-- block; glimpses and previews; and opens the user placed (a split, a tab).

local ORIGINS = { files = true, palette = true, link = true, drop = true }
local HOWS = { default = true, replace = true }

local STATE = (tern.getenv("XDG_STATE_HOME") or ((tern.getenv("HOME") or "") .. "/.local/state")) .. "/nvim/"
local REGISTRY = STATE .. "tern-panes/"
local TOASTS = STATE .. "tern-notify/"
-- Where /proc exists, a registered Neovim must still run: a crash leaves its file behind.
local HAS_PROC = (pcall(tern.fs.read, "/proc/self/comm"))

local function runs_nvim(pane: number): boolean
	local ok, pid = pcall(tern.fs.read, REGISTRY .. string.format("%.0f", pane), 64)
	if not ok then
		return false
	end
	local digits = string.match(pid, "%d+")
	if digits == nil then
		return false
	end
	if not HAS_PROC then
		return true
	end
	local alive, comm = pcall(tern.fs.read, "/proc/" .. digits .. "/comm")
	return alive and string.match(comm, "^nvim") ~= nil
end

-- The focused pane when it runs Neovim, else a pane running Neovim in the focused pane's tab.
local function nvim_pane(cx: WindowCx): number?
	local focused = cx.session:focused()
	if focused == nil then
		return nil
	end
	if runs_nvim(focused) then
		return focused
	end
	local info = cx.session:pane(focused)
	if info == nil then
		return nil
	end
	for _, other in cx.session:panes() do
		if other.tab == info.tab and not other.parked and runs_nvim(other.pane) then
			return other.pane
		end
	end
	return nil
end

tern.route.open(function(req, cx)
	if not ORIGINS[req.origin] or not HOWS[req.how] or string.find(req.path, "%c") then
		return nil
	end
	local pane = nvim_pane(cx)
	if pane == nil then
		return nil
	end
	cx:run(pane, string.format("\28\14:TernOpen %d %d %s\r", req.line or 0, req.col or 0, req.path))
	cx.layout:focus(pane)
	return { handled = true }
end)

tern.command({
	id = "notify",
	title = "Show Neovim notifications",
	icon = "app-vim",
	-- Run by Neovim, never from the palette.
	available = function()
		return false
	end,
	run = function(cx)
		local listed, names = pcall(tern.fs.list, TOASTS)
		if not listed then
			return
		end
		-- Names start with the pane id and end with a zero-padded clock: listed in order per pane.
		for _, name in names do
			local path = TOASTS .. name
			local read, text = pcall(tern.fs.read, path, 16 * 1024)
			pcall(tern.fs.remove, path)
			local decoded, toast = pcall(tern.json.decode, if read then text else "")
			if decoded and type(toast) == "table" and type(toast.title) == "string" then
				cx:toast(if toast.level == "error" then "error" else "info", toast.title, toast.body)
			end
		end
	end,
})
