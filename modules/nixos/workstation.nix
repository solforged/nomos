{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.nixos.workstation;
  themeCfg = config.nomos.theme;
  isNvidia = config.nomos.nixos.nvidia.enable;

  dark = themeCfg.palette.dark;
  light = themeCfg.palette.light;
  mono = themeCfg.font.mono;

  hex = c: lib.removePrefix "#" c;
  hexLower = c: lib.toLower (hex c);
  ansi = p: idx: builtins.elemAt p.ansi idx;

  mkGhosttyTheme = p: {
    background = hex p.bg;
    foreground = hex p.fg;
    cursor-color = hex p.cursor;
    selection-background = hex p.selection;
    selection-foreground = hex p.fg;
    palette = lib.imap0 (i: c: "${toString i}=${c}") p.ansi;
  };

  screenshotScript = pkgs.writeShellScript "nomos-screenshot" ''
    set -eu
    dir="''${XDG_PICTURES_DIR:-$HOME/Pictures}/screenshots"
    mkdir -p "$dir"
    file="$dir/$(date +%Y-%m-%d_%H-%M-%S).png"
    geom="$(${lib.getExe pkgs.slurp})"
    ${lib.getExe pkgs.grim} -g "$geom" - | tee "$file" | ${lib.getExe' pkgs.wl-clipboard "wl-copy"} -t image/png
    ${lib.getExe pkgs.libnotify} "Screenshot saved" "$file"
  '';

  tuigreetCmd = lib.concatStringsSep " " [
    (lib.getExe pkgs.tuigreet)
    "--time"
    "--asterisks"
    "--remember"
    "--remember-user-session"
    "--sessions ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions"
    "--cmd '${lib.getExe pkgs.uwsm} start -e -D Hyprland hyprland.desktop'"
  ];

  # Hyprland v0.57+ configures exclusively in Lua (~/.config/hypr/hyprland.lua).
  hyprlandLua = ''
    -- Starter Hyprland configuration for ${host.name}.
    -- Edit modules/nixos/workstation.nix (or split out host overrides) as you tune monitors and binds.

    hl.monitor({
      output = "",
      mode = "preferred",
      position = "auto",
      scale = "auto",
    })

    hl.env("XCURSOR_SIZE", "24")
    hl.env("HYPRCURSOR_SIZE", "24")
    hl.env("QT_QPA_PLATFORM", "wayland;xcb")
    hl.env("GDK_BACKEND", "wayland,x11,*")
    hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
    ${lib.optionalString isNvidia ''
      hl.env("LIBVA_DRIVER_NAME", "nvidia")
      hl.env("GBM_BACKEND", "nvidia-drm")
      hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
    ''}
    hl.config({
      general = {
        gaps_in = 4,
        gaps_out = 8,
        border_size = 2,
        col = {
          active_border = "rgba(${hexLower dark.accent}ee)",
          inactive_border = "rgba(${hexLower dark.border}aa)",
        },
        layout = "dwindle",
      },

      decoration = {
        rounding = 6,
        blur = {
          enabled = false,
        },
        shadow = {
          enabled = false,
        },
      },

      animations = {
        enabled = true,
      },

      dwindle = {
        preserve_split = true,
      },

      input = {
        kb_layout = "us",
        follow_mouse = 1,
      },

      misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        background_color = "rgb(${hexLower dark.bg})",
      },
    })

    local mod = "SUPER"

    -- Launchers & session controls
    hl.bind(mod .. " + Return", hl.dsp.exec_cmd("ghostty"))
    hl.bind(mod .. " + D", hl.dsp.exec_cmd("fuzzel"))
    hl.bind(mod .. " + B", hl.dsp.exec_cmd("brave"))
    hl.bind(mod .. " + Escape", hl.dsp.exec_cmd("hyprlock"))
    hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd("${screenshotScript}"))
    hl.bind(mod .. " + SHIFT + E", hl.dsp.exec_cmd("uwsm stop"))

    -- Window management
    hl.bind(mod .. " + Q", hl.dsp.window.close())
    hl.bind(mod .. " + F", hl.dsp.window.fullscreen())
    hl.bind(mod .. " + V", hl.dsp.window.float({ action = "toggle" }))
    hl.bind(mod .. " + P", hl.dsp.layout("togglesplit"))

    -- Focus (Vim keys + arrows)
    local dirs = {
      { "H", "left" },
      { "J", "down" },
      { "K", "up" },
      { "L", "right" },
      { "left", "left" },
      { "down", "down" },
      { "up", "up" },
      { "right", "right" },
    }
    for _, d in ipairs(dirs) do
      hl.bind(mod .. " + " .. d[1], hl.dsp.focus({ direction = d[2] }))
      hl.bind(mod .. " + SHIFT + " .. d[1], hl.dsp.window.swap({ direction = d[2] }))
    end

    -- Workspaces 1..10
    for i = 1, 10 do
      local key = i % 10
      hl.bind(mod .. " + " .. key, hl.dsp.focus({ workspace = i }))
      hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
    end

    -- Mouse move/resize
    hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
    hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

    -- Audio & media keys
    hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
    hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { locked = true, repeating = true })
    hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
    hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })
    hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
    hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
    hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
    hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })

    -- Baseline window rules
    hl.window_rule({
      name = "suppress-maximize-events",
      match = { class = ".*" },
      suppress_event = "maximize",
    })

    hl.window_rule({
      name = "fix-xwayland-drags",
      match = {
        class = "^$",
        title = "^$",
        xwayland = true,
        float = true,
        fullscreen = false,
        pin = false,
      },
      no_focus = true,
    })

    hl.window_rule({
      name = "float-utilities",
      match = { class = "^(org\\.pulseaudio\\.pavucontrol|\\.blueman-manager-wrapped)$" },
      float = true,
    })
  '';

  waybarCss = ''
    * {
      border: none;
      border-radius: 0;
      font-family: "${mono.name}", "Symbols Nerd Font", monospace;
      font-size: ${toString mono.size}px;
      min-height: 0;
    }

    window#waybar {
      background: ${dark.bg};
      color: ${dark.fg};
      border-bottom: 1px solid ${dark.border};
    }

    #workspaces button {
      padding: 0 8px;
      color: ${dark.dim};
      background: transparent;
    }

    #workspaces button.active {
      color: ${dark.bg};
      background: ${dark.accent};
    }

    #workspaces button.urgent {
      color: ${dark.bg};
      background: ${ansi dark 1};
    }

    #clock,
    #pulseaudio,
    #network,
    #cpu,
    #memory,
    #tray {
      padding: 0 10px;
    }

    #pulseaudio.muted,
    #network.disconnected {
      color: ${dark.dim};
    }
  '';
in
{
  options.nomos.nixos.workstation = {
    enable = lib.mkEnableOption "NixOS Hyprland Wayland desktop starter, PipeWire audio, Bluetooth, and greetd login";
  };

  config = lib.mkIf cfg.enable {
    programs.hyprland = {
      enable = true;
      withUWSM = true;
      xwayland.enable = true;
    };

    services = {
      greetd = {
        enable = true;
        useTextGreeter = true;
        settings.default_session = {
          command = tuigreetCmd;
          user = "greeter";
        };
      };

      pulseaudio.enable = false;
      pipewire = {
        enable = true;
        alsa = {
          enable = true;
          support32Bit = true;
        };
        pulse.enable = true;
      };

      blueman.enable = true;
    };

    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
    };

    security.pam.services.hyprlock = { };

    environment.sessionVariables.NIXOS_OZONE_WL = "1";

    home-manager.users.${host.user} = {
      home = {
        packages = [
          pkgs.brave
          pkgs.grim
          pkgs.libnotify
          pkgs.pavucontrol
          pkgs.playerctl
          pkgs.slurp
          pkgs.wl-clipboard
          pkgs.xdg-utils
        ];

        sessionVariables.BROWSER = "brave";
      };

      xdg.mimeApps = {
        enable = true;
        defaultApplications = {
          "text/html" = "brave-browser.desktop";
          "x-scheme-handler/http" = "brave-browser.desktop";
          "x-scheme-handler/https" = "brave-browser.desktop";
          "x-scheme-handler/about" = "brave-browser.desktop";
          "x-scheme-handler/unknown" = "brave-browser.desktop";
        };
      };

      dconf.settings."org/gnome/desktop/interface" = {
        color-scheme = "prefer-dark";
        monospace-font-name = "${mono.name} ${toString mono.size}";
      };

      wayland.windowManager.hyprland = {
        enable = true;
        configType = "lua";
        portalPackage = null;
        # UWSM owns graphical-session.target and environment activation.
        systemd.enable = false;
        extraConfig = hyprlandLua;
      };

      programs = {
        ghostty = {
          enable = true;
          enableZshIntegration = true;
          themes = lib.mkIf themeCfg.enable {
            nord-dark = mkGhosttyTheme dark;
            nord-light = mkGhosttyTheme light;
          };
          settings = {
            window-padding-x = 8;
            window-padding-y = 8;
            confirm-close-surface = false;
          }
          // lib.optionalAttrs themeCfg.enable (
            {
              font-family = mono.name;
              font-size = mono.size;
              theme = "dark:nord-dark,light:nord-light";
            }
            // lib.optionalAttrs (!mono.ligatures) {
              font-feature = [
                "-calt"
                "-liga"
                "-dlig"
              ];
            }
          );
        };

        waybar = {
          enable = true;
          systemd.enable = true;
          settings.mainBar = {
            layer = "top";
            position = "top";
            height = 28;
            modules-left = [ "hyprland/workspaces" ];
            modules-center = [ "clock" ];
            modules-right = [
              "pulseaudio"
              "network"
              "cpu"
              "memory"
              "tray"
            ];

            clock.format = "{:%a %b %d  %H:%M}";
            pulseaudio = {
              format = "vol {volume}%";
              format-muted = "muted";
              on-click = "pavucontrol";
            };
            network = {
              format-wifi = "wifi {essid}";
              format-ethernet = "eth {ifname}";
              format-disconnected = "offline";
              tooltip-format = "{ifname}: {ipaddr}/{cidr}";
            };
            cpu.format = "cpu {usage}%";
            memory.format = "mem {percentage}%";
            tray.spacing = 8;
          };
          style = waybarCss;
        };

        fuzzel = {
          enable = true;
          settings = {
            main = {
              font = "${mono.name}:size=${toString mono.size}";
              launch-prefix = "uwsm app -- ";
              terminal = "ghostty -e";
            };
            colors = lib.mkIf themeCfg.enable {
              background = "${hexLower dark.bg}f2";
              text = "${hexLower dark.fg}ff";
              match = "${hexLower dark.accent}ff";
              selection = "${hexLower dark.selection}ff";
              selection-text = "${hexLower dark.fg}ff";
              selection-match = "${hexLower dark.accent}ff";
              border = "${hexLower dark.accent}ff";
            };
            border = {
              width = 2;
              radius = 6;
            };
          };
        };

        hyprlock = {
          enable = true;
          settings = {
            general.hide_cursor = true;
            background = [
              {
                monitor = "";
                color = "rgb(${hexLower dark.bg})";
              }
            ];
            label = [
              {
                monitor = "";
                text = "$TIME";
                color = "rgb(${hexLower dark.fg})";
                font_size = 48;
                font_family = mono.name;
                position = "0, 80";
                halign = "center";
                valign = "center";
              }
            ];
            input-field = [
              {
                monitor = "";
                size = "260, 44";
                position = "0, -20";
                halign = "center";
                valign = "center";
                outline_thickness = 2;
                outer_color = "rgb(${hexLower dark.accent})";
                inner_color = "rgb(${hexLower dark.surface})";
                font_color = "rgb(${hexLower dark.fg})";
                check_color = "rgb(${hexLower (ansi dark 3)})";
                fail_color = "rgb(${hexLower (ansi dark 1)})";
                fade_on_empty = false;
                placeholder_text = "Password";
              }
            ];
          };
        };
      };

      services = {
        hyprpolkitagent.enable = true;
        mako = {
          enable = true;
          settings = {
            font = "${mono.name} ${toString mono.size}";
            default-timeout = 5000;
            border-radius = 6;
            border-size = 2;
            padding = "10";
          }
          // lib.optionalAttrs themeCfg.enable {
            background-color = dark.surface;
            text-color = dark.fg;
            border-color = dark.accent;
          };
        };
      };
    };
  };
}
