{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.nixos.gaming;
  workstationCfg = config.nomos.nixos.workstation;

  hasNumericScale =
    workstationCfg.enable
    && (builtins.isFloat workstationCfg.monitorScale || builtins.isInt workstationCfg.monitorScale)
    && workstationCfg.monitorScale != 1;

  # Lutris runs in its own FHS env, so launchers/overlays it invokes need to be
  # present inside that env as well as on the user PATH.
  lutrisPackage = pkgs.lutris.override {
    extraPkgs = p: [
      p.gamemode
      p.gamescope
      p.mangohud
      p.umu-launcher
      p.wineWow64Packages.staging
      p.winetricks
    ];
  };

  # Shared class regex for game windows; Lutris launcher adds itself for workspace routing.
  # Escaped for a Lua double-quoted string so Hyprland's regex receives `\.exe`.
  gameClassPattern = "steam_app_.*|steam_proton|gamescope|.*\\\\.exe";

  workspaceRulesLua = lib.optionalString (cfg.workspace != null) ''
    -- Open launchers and games silently on workspace ${toString cfg.workspace} so active work stays undisturbed.
    local gamingWorkspace = "${toString cfg.workspace} silent"

    hl.window_rule({
      name = "gaming-workspace",
      match = { class = "^(${gameClassPattern}|net\\.lutris\\.Lutris|lutris)$" },
      workspace = gamingWorkspace,
    })

    -- Leave untitled XWayland dropdowns and tray menus on the active workspace.
    hl.window_rule({
      name = "gaming-workspace-steam",
      match = {
        class = "^steam$",
        title = ".+",
      },
      workspace = gamingWorkspace,
    })

    -- Catch Wayland or native games that declare wp_content_type_v1 = game.
    hl.window_rule({
      name = "gaming-workspace-content",
      match = { content = "game" },
      workspace = gamingWorkspace,
    })
  '';

  hyprlandLua = ''
    -- Gaming window rules (modules/nixos/gaming.nix).
    do
      local function has_tag(win, name)
        for _, tag in ipairs(win and win.tags or {}) do
          if tag:gsub("%*$", "") == name then
            return true
          end
        end
        return false
      end

    ${workspaceRulesLua}
      -- Tag every game window so idle-inhibit and cursor rules target one tag.
      hl.window_rule({
        name = "tag-games-content",
        match = { content = "game" },
        tag = "+game",
      })

      hl.window_rule({
        name = "tag-games-class",
        match = { class = "^(${gameClassPattern})$" },
        tag = "+game",
      })

      -- Keep the screen awake during fullscreen games and Steam Big Picture.
      hl.window_rule({
        name = "game-idle-inhibit",
        match = { tag = "game" },
        idle_inhibit = "fullscreen",
      })

      hl.window_rule({
        name = "steam-idle-inhibit",
        match = { class = "^steam$" },
        idle_inhibit = "fullscreen",
      })

      -- Keep Steam's main window tiled; float dialogs, Friends List, and toasts.
      hl.window_rule({
        name = "float-steam-subwindows",
        match = {
          class = "^steam$",
          title = "negative:^Steam$",
        },
        float = true,
      })

      hl.window_rule({
        name = "steam-toasts-no-focus",
        match = {
          class = "^steam$",
          title = "^notificationtoasts_.*$",
        },
        no_initial_focus = true,
      })

      -- Controller play generates no pointer movement, so hide an idle cursor
      -- after 2 seconds while a game is focused and restore the default on leave.
      local saved_cursor_timeout = nil
      local function update_game_cursor(win)
        local focused_game = has_tag(win, "game")
        if focused_game and saved_cursor_timeout == nil then
          saved_cursor_timeout = hl.get_config("cursor.inactive_timeout")
          if saved_cursor_timeout == 0 then
            hl.config({ cursor = { inactive_timeout = 2 } })
          end
        elseif not focused_game and saved_cursor_timeout ~= nil then
          if saved_cursor_timeout == 0 then
            hl.config({ cursor = { inactive_timeout = 0 } })
          end
          saved_cursor_timeout = nil
        end
      end

      -- Native Linux Steam games keep their own window class instead of
      -- steam_app_<id>; Steam exports SteamGameId only to launched games.
      local function steam_game_id(pid)
        local file = pid and pid > 0 and io.open("/proc/" .. tostring(pid) .. "/environ", "rb")
        if not file then
          return nil
        end
        local env = "\0" .. (file:read("*a") or "")
        file:close()
        local id = env:match("%zSteamGameId=(%d+)%z")
        return id ~= "0" and id or nil
      end

      hl.on("window.open", function(win)
        if not win or win.floating or has_tag(win, "game") then
          return
        end
        local class = win.class or ""
        if class == "steam" or class:match("browser") or has_tag(win, "terminal") then
          return
        end
        if not steam_game_id(win.pid) then
          return
        end
        hl.dispatch(hl.dsp.window.tag({ tag = "+game", window = win }))
        ${lib.optionalString (cfg.workspace != null) ''
          hl.dispatch(hl.dsp.window.move({ workspace = ${builtins.toJSON cfg.workspace}, follow = false, window = win }))
        ''}
        update_game_cursor(hl.get_active_window())
      end)

      hl.on("window.active", update_game_cursor)
      hl.on("config.reloaded", function()
        saved_cursor_timeout = nil
        update_game_cursor(hl.get_active_window())
      end)
    end
  '';
in
{
  options.nomos.nixos.gaming = {
    enable = lib.mkEnableOption "NixOS gaming stack (Steam, Lutris, Proton-GE, GameMode, Gamescope, MangoHud)";

    workspace = lib.mkOption {
      type = lib.types.nullOr (lib.types.either lib.types.ints.positive lib.types.str);
      default = 9;
      example = 9;
      description = "Hyprland workspace where gaming launchers and games open silently; set null to disable routing.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs = {
      # Also enables hardware.steam-hardware (controller udev rules + uinput),
      # 32-bit graphics, and 32-bit PipeWire ALSA support.
      steam = {
        enable = true;
        # Scales Steam's XWayland UI to match the panel scale when workstation.nix
        # sets xwayland.force_zero_scaling = true.
        package = pkgs.steam.override {
          extraEnv = lib.optionalAttrs hasNumericScale {
            STEAM_FORCE_DESKTOPUI_SCALING = toString workstationCfg.monitorScale;
          };
        };
        protontricks.enable = true;
        extraCompatPackages = [ pkgs.proton-ge-bin ];
        extraPackages = [
          pkgs.gamemode
          pkgs.gamescope
          pkgs.mangohud
        ];
      };

      gamemode.enable = true;

      # Leave capSysNice off so `gamescope -- %command%` works inside Steam's
      # bubblewrap runtime without capability inheritance failures.
      gamescope.enable = true;
    };

    users.users.${host.user}.extraGroups = [ "gamemode" ];

    home-manager.users.${host.user} = {
      home.packages = [
        lutrisPackage
        pkgs.umu-launcher
        pkgs.wineWow64Packages.staging
        pkgs.winetricks
      ];

      programs.mangohud.enable = true;

      wayland.windowManager.hyprland.extraConfig = lib.mkIf workstationCfg.enable (
        lib.mkAfter hyprlandLua
      );
    };
  };
}
