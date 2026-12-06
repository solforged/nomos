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

  workspaceRulesLua = lib.optionalString (cfg.workspace != null) ''
    do
      -- Open launchers and games silently on workspace ${toString cfg.workspace} so active work stays undisturbed.
      local gamingWorkspace = "${toString cfg.workspace} silent"

      hl.window_rule({
        name = "gaming-workspace",
        match = { class = "^(steam_app_.*|net\\.lutris\\.Lutris|lutris|gamescope|.*\\.exe)$" },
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
    end

  '';

  hyprlandLua = ''
    -- Gaming window rules (modules/nixos/gaming.nix).
    ${workspaceRulesLua}-- Keep Steam's main window tiled; float dialogs, Friends List, and toasts.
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
