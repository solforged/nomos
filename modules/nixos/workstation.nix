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

  cursorSize = 24;

  # Omarchy's default Nord theme wallpaper (City View, 3840x2160 WebP), pinned
  # to omacom/omarchy-themes-backgrounds v2026.12.01.
  defaultWallpaper = pkgs.fetchurl {
    name = "omarchy-nord-city-view.webp";
    url = "https://raw.githubusercontent.com/omacom/omarchy-themes-backgrounds/9296ce85bd77913e15ec20176d72e6d57d698295/nord/0-city-view.webp";
    hash = "sha256-tkm5CC3Ut1qyMsLUmBtO5vQt8rgieF28njqTnm6OKJQ=";
  };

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

  # Toggle: the first run records a slurp region until a second run sends
  # SIGINT. The "Recording" notification persists so a forgotten recording
  # stays visible, then is replaced by "saved" in place.
  screenrecordScript = pkgs.writeShellApplication {
    name = "nomos-screenrecord";
    runtimeInputs = [
      pkgs.libnotify
      pkgs.procps
      pkgs.slurp
      pkgs.wf-recorder
    ];
    text = ''
      if pgrep -x wf-recorder >/dev/null; then
        pkill -INT -x wf-recorder
        exit 0
      fi

      geom="$(slurp)" || exit 0
      dir="''${XDG_VIDEOS_DIR:-$HOME/Videos}/recordings"
      mkdir -p "$dir"
      file="$dir/$(date +%Y-%m-%d_%H-%M-%S).mp4"

      id="$(notify-send --print-id --expire-time=0 "Recording" "Run again (SUPER + SHIFT + R) to stop")"
      wf-recorder --geometry "$geom" --codec ${
        if isNvidia then "h264_nvenc" else "libx264"
      } --framerate 60 --file "$file" || true
      notify-send --replace-id="$id" "Recording saved" "$file"
    '';
  };

  # Night light: on from nightStart until nightEnd (local time, HH:MM).
  nightTemperature = 4000;
  nightStart = "20:00";
  nightEnd = "07:00";

  # Sole owner of night-light state. hyprsunset starts at identity each
  # session and its IPC keeps reporting the last temperature after
  # `identity`, so on/off lives in a runtime marker that clears at logout
  # just as hyprsunset resets. `auto` applies the schedule; a manual
  # `toggle` holds until the next schedule boundary runs `auto` again.
  nightlightScript = pkgs.writeShellApplication {
    name = "nomos-nightlight";
    runtimeInputs = [
      config.programs.hyprland.package
      pkgs.coreutils
    ];
    text = ''
      state="$XDG_RUNTIME_DIR/nomos-nightlight"

      on() {
        hyprctl hyprsunset temperature ${toString nightTemperature} >/dev/null
        touch "$state"
      }

      off() {
        hyprctl hyprsunset identity >/dev/null
        rm -f "$state"
      }

      case "''${1:-toggle}" in
        toggle) if [ -e "$state" ]; then off; else on; fi ;;
        auto)
          now=$((10#$(date +%H%M)))
          if [ "$now" -ge $((10#${lib.replaceStrings [ ":" ] [ "" ] nightStart})) ] \
            || [ "$now" -lt $((10#${lib.replaceStrings [ ":" ] [ "" ] nightEnd})) ]; then
            on
          else
            off
          fi
          ;;
        *)
          echo "usage: nomos-nightlight [toggle|auto]" >&2
          exit 64
          ;;
      esac
    '';
  };

  # Walker is the launcher UI; Elephant (a user service) supplies its
  # providers: apps, calc, clipboard, symbols, files, and the menus below.
  # Menu actions run as children of elephant.service, so anything long-lived
  # goes through `uwsm app --` to get its own unit.
  tomlFormat = pkgs.formats.toml { };

  flakeDir = config.programs.nh.flake;
  hmCfg = config.home-manager.users.${host.user};
  editor = hmCfg.home.sessionVariables.EDITOR or "nano";

  app = cmd: "uwsm app -- ${cmd}";
  terminal = flags: cmd: app "ghostty --working-directory=${flakeDir} ${flags} -e ${cmd}";
  # Interactive tools close with the program.
  tui = terminal "";
  # One-shot commands keep the window open so output (and sudo) stay readable.
  inTerminal = terminal "--wait-after-command";
  action = text: icon: cmd: {
    inherit text icon;
    actions.run = cmd;
  };
  submenu = text: icon: menu: {
    inherit text icon;
    submenu = menu;
  };

  # Omarchy-style nested system menu on SUPER + ALT + space: one Elephant
  # menu per level, linked by `submenu`; Escape returns to `parent`.
  systemMenus = {
    nomos = {
      name_pretty = "Menu";
      icon = "start-here";
      entries = [
        (submenu "Learn" "help-browser" "learn")
        (submenu "Capture" "applets-screenshooter" "capture")
        (submenu "Toggle" "preferences-desktop" "toggle")
        (submenu "Setup" "preferences-system" "setup")
        (submenu "Update" "system-software-update" "update")
        (submenu "System" "system-shutdown" "power")
      ];
    };

    learn.entries = [
      (submenu "Keybindings" "input-keyboard" "keybinds")
      (action "Hyprland wiki" "help-browser" (app "xdg-open https://wiki.hypr.land"))
      (action "NixOS options" "nix-snowflake" (app "xdg-open https://search.nixos.org/options"))
      (action "Home Manager options" "nix-snowflake" (
        app "xdg-open https://home-manager-options.extranix.com"
      ))
    ];

    capture.entries = [
      (action "Screenshot region" "applets-screenshooter" (app "${screenshotScript}"))
      (action "Record region (start/stop)" "media-record" (app (lib.getExe screenrecordScript)))
      (action "Colour picker" "color-picker" (app "hyprpicker --autocopy"))
    ];

    toggle.entries = [
      (action "Top bar" "preferences-desktop-display"
        "systemctl --user kill --signal=SIGUSR1 waybar.service"
      )
      (action "Do not disturb" "notification-disabled" "makoctl mode -t do-not-disturb")
      (action "Night light" "redshift" "${lib.getExe nightlightScript} toggle")
    ];

    setup.entries = [
      (action "Audio" "audio-volume-high" (app "pavucontrol"))
      (action "Bluetooth" "bluetooth" (app "blueman-manager"))
      (action "Network" "network-wireless" (tui "nmtui"))
      (action "Edit configuration" "accessories-text-editor" (tui "${editor} ."))
    ];

    update.entries = [
      (action "Rebuild system" "system-software-update" (inTerminal "nh os switch ${flakeDir}"))
      (action "Update inputs & rebuild" "software-update-available" (
        inTerminal "nh os switch --update ${flakeDir}"
      ))
      (action "Clean old generations" "edit-clear-all" (inTerminal "nh clean all"))
    ];

    power.entries = [
      (action "Activity monitor" "utilities-system-monitor" (tui "btop"))
      (action "Lock" "system-lock-screen" "loginctl lock-session")
      (action "Log out" "system-log-out" "uwsm stop")
      (action "Suspend" "system-suspend" "systemctl suspend")
      (action "Reboot" "system-reboot" "systemctl reboot")
      (action "Shut down" "system-shutdown" "systemctl poweroff")
    ];
  };

  mkSystemMenu =
    name: menu:
    tomlFormat.generate "elephant-menu-${name}.toml" (
      {
        inherit name;
        name_pretty = lib.toSentenceCase name;
        fixed_order = true;
      }
      // lib.optionalAttrs (name != "nomos") {
        parent = "nomos";
        hide_from_providerlist = true;
      }
      // menu
    );

  # Lists every bind that carries a `description`, so labelling a bind in
  # hyprlandLua is what puts it in the cheatsheet.
  keybindsMenu = ''
    Name = "keybinds"
    NamePretty = "Keybindings"
    Icon = "input-keyboard"
    FixedOrder = true

    function GetEntries()
      local entries = {}
      local handle = io.popen([[${lib.getExe' config.programs.hyprland.package "hyprctl"} binds -j | ${lib.getExe pkgs.jq} -r '
        def bit($n): ((. / $n) | floor) % 2 == 1;
        def mods:
          [ [64, "SUPER"], [4, "CTRL"], [8, "ALT"], [1, "SHIFT"] ] as $names
          | . as $mask
          | [ $names[] as [$bit, $name] | select($mask | bit($bit)) | $name ];
        .[]
        | select(.has_description)
        | "\((.modmask | mods) + [.key] | join(" + "))\t\(.description)"
      ']])
      if handle then
        for line in handle:lines() do
          local combo, desc = line:match("^(.-)\t(.*)$")
          if combo then
            table.insert(entries, { Text = desc, Subtext = combo })
          end
        end
        handle:close()
      end
      return entries
    end
  '';

  # Walker's default theme, recoloured: its palette is five @define-color
  # lines, and a theme's style.css replaces the default CSS wholesale.
  walkerStyle =
    let
      head = pkgs.writeText "walker-nomos-head.css" ''
        @define-color window_bg_color ${dark.bg};
        @define-color accent_bg_color ${dark.accent};
        @define-color theme_fg_color ${dark.fg};
        @define-color error_bg_color ${ansi dark 1};
        @define-color error_fg_color ${dark.fg};
      '';
      tail = pkgs.writeText "walker-nomos-tail.css" ''
        * {
          font-family: "${mono.name}", "Symbols Nerd Font", monospace;
        }

        .box-wrapper {
          border-radius: 6px;
          border: 2px solid @accent_bg_color;
        }
      '';
    in
    pkgs.runCommand "walker-nomos-style.css" { } ''
      cat ${head} > $out
      grep -v '^@define-color' ${pkgs.walker.src}/resources/themes/default/style.css >> $out
      cat ${tail} >> $out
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
      -- "preferred" picks 60 Hz on high-refresh panels; highrr takes the fastest mode.
      mode = "highrr",
      position = "auto",
      scale = ${builtins.toJSON cfg.monitorScale},
    })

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
        -- Match the Macs (modules/darwin/workstation.nix), which count in 15 ms
        -- ticks: InitialKeyRepeat = 10 -> 150 ms, KeyRepeat = 1 -> ~67/s.
        repeat_delay = 150,
        repeat_rate = 67,
      },

      misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        background_color = "rgb(${hexLower dark.bg})",
      },

      -- Render XWayland clients at native resolution instead of upscaling
      -- them blurrily on fractional-scale outputs.
      xwayland = {
        force_zero_scaling = true,
      },
    })

    -- Calm motion: one quick ease-out curve, no overshoot, 150-300 ms
    -- (speed is in tenths of a second). Unset, everything inherits an
    -- 800 ms global default.
    hl.curve("out", { type = "bezier", points = { {0.23, 1}, {0.32, 1} } })
    hl.animation({ leaf = "global",           enabled = true, speed = 3,   bezier = "out" })
    hl.animation({ leaf = "windowsIn",        enabled = true, speed = 2.5, bezier = "out",    style = "popin 92%" })
    hl.animation({ leaf = "windowsOut",       enabled = true, speed = 1.5, bezier = "linear", style = "popin 92%" })
    hl.animation({ leaf = "windowsMove",      enabled = true, speed = 2.5, bezier = "out" })
    hl.animation({ leaf = "border",           enabled = true, speed = 3,   bezier = "out" })
    hl.animation({ leaf = "fade",             enabled = true, speed = 2,   bezier = "out" })
    hl.animation({ leaf = "layersIn",         enabled = true, speed = 2,   bezier = "out",    style = "fade" })
    hl.animation({ leaf = "layersOut",        enabled = true, speed = 1.2, bezier = "linear", style = "fade" })
    hl.animation({ leaf = "workspaces",       enabled = true, speed = 3,   bezier = "out",    style = "slidefade 15%" })
    hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 3,   bezier = "out",    style = "slidefadevert 15%" })

    local mod = "SUPER"

    -- Every bind carries a description: the Keybindings menu (SUPER + /) lists them.

    -- Discovery (Walker; type ; in the launcher to list every provider)
    hl.bind(mod .. " + space", hl.dsp.exec_cmd("walker"), { description = "Launcher" })
    hl.bind(mod .. " + ALT + space", hl.dsp.exec_cmd("walker -m menus:nomos"), { description = "System menu" })
    hl.bind(mod .. " + slash", hl.dsp.exec_cmd("walker -m menus:keybinds"), { description = "Keybinding cheatsheet" })
    hl.bind(mod .. " + CTRL + V", hl.dsp.exec_cmd("walker -m clipboard"), { description = "Clipboard history" })
    hl.bind(mod .. " + CTRL + E", hl.dsp.exec_cmd("walker -m symbols"), { description = "Emoji & symbols" })

    -- Apps & session controls
    hl.bind(mod .. " + Return", hl.dsp.exec_cmd("ghostty"), { description = "Terminal" })
    hl.bind(mod .. " + B", hl.dsp.exec_cmd("brave"), { description = "Browser" })
    hl.bind(mod .. " + Escape", hl.dsp.exec_cmd("loginctl lock-session"), { description = "Lock screen" })
    hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd("${screenshotScript}"), { description = "Screenshot region" })
    hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("${app (lib.getExe screenrecordScript)}"), { description = "Record region (start/stop)" })
    hl.bind(mod .. " + SHIFT + E", hl.dsp.exec_cmd("uwsm stop"), { description = "Log out" })

    -- Window management
    hl.bind(mod .. " + Q", hl.dsp.window.close(), { description = "Close window" })
    hl.bind(mod .. " + F", hl.dsp.window.fullscreen(), { description = "Toggle fullscreen" })
    hl.bind(mod .. " + V", hl.dsp.window.float({ action = "toggle" }), { description = "Toggle floating" })
    hl.bind(mod .. " + P", hl.dsp.layout("togglesplit"), { description = "Toggle split direction" })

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
      hl.bind(mod .. " + " .. d[1], hl.dsp.focus({ direction = d[2] }), { description = "Focus " .. d[2] })
      hl.bind(mod .. " + SHIFT + " .. d[1], hl.dsp.window.swap({ direction = d[2] }), { description = "Swap window " .. d[2] })
    end

    -- Workspaces 1..10
    for i = 1, 10 do
      local key = i % 10
      hl.bind(mod .. " + " .. key, hl.dsp.focus({ workspace = i }), { description = "Go to workspace " .. i })
      hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }), { description = "Move window to workspace " .. i })
    end

    -- Mouse move/resize
    hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Drag window" })
    hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize window" })

    -- Audio & media keys
    hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true, description = "Volume up" })
    hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { locked = true, repeating = true, description = "Volume down" })
    hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true, description = "Mute output" })
    hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true, description = "Mute microphone" })
    hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true, description = "Next track" })
    hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true, description = "Previous track" })
    hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Play/pause" })
    hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Play/pause" })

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

    #custom-menu {
      padding: 0 10px;
      color: ${dark.accent};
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

    #pulseaudio,
    #network,
    #cpu,
    #memory,
    #custom-menu {
      font-size: ${toString (mono.size + 3)}px;
    }

    #pulseaudio.muted,
    #network.disconnected {
      color: ${dark.dim};
    }

    #cpu.warning,
    #memory.warning {
      color: ${ansi dark 3};
    }

    #cpu.critical,
    #memory.critical {
      color: ${ansi dark 1};
    }
  '';
in
{
  options.nomos.nixos.workstation = {
    enable = lib.mkEnableOption "NixOS Hyprland Wayland desktop starter, PipeWire audio, Bluetooth, and greetd login";

    monitorScale = lib.mkOption {
      type = lib.types.either (lib.types.enum [ "auto" ]) lib.types.numbers.positive;
      default = "auto";
      example = 1.25;
      description = "Hyprland output scale for the catch-all monitor rule; prefer factors that divide the panel resolution evenly.";
    };

    wallpaper = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = if themeCfg.enable then defaultWallpaper else null;
      defaultText = lib.literalExpression "Omarchy Nord default wallpaper when nomos.theme.enable";
      description = "Desktop wallpaper rendered by hyprpaper across all monitors; set null for a solid Nord background.";
    };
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

      # Enroll with `fprintd-enroll`. The PAM hook stays off: it would add
      # fingerprint auth to every service, including sudo and polkit.
      # hyprlock talks to fprintd directly instead.
      fprintd = {
        enable = true;
        enablePam = false;
      };
    };

    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
    };

    security.pam.services.hyprlock = { };

    # polkit forgets registered agents when it restarts (a rebuild that touches
    # PAM or polkit config), and hyprpolkitagent doesn't re-register, so auth
    # prompts would be refused silently until the next login. `+` escapes
    # polkit's sandbox, which hides /run/user; `-` ignores boot, before the
    # user manager exists.
    systemd.services.polkit.serviceConfig.ExecStartPost = [
      "-+${config.systemd.package}/bin/systemctl --user --machine=${host.user}@.host --no-block try-restart hyprpolkitagent.service"
    ];

    environment.sessionVariables.NIXOS_OZONE_WL = "1";

    home-manager.users.${host.user} = {
      home = {
        packages = [
          pkgs.brave
          pkgs.grim
          # Elephant's clipboard provider shells out to `identify` for images.
          pkgs.imagemagick
          pkgs.hyprpicker
          pkgs.libnotify
          pkgs.pavucontrol
          pkgs.playerctl
          pkgs.slurp
          pkgs.wl-clipboard
          pkgs.xdg-utils
        ];

        sessionVariables = {
          BROWSER = "brave";
          # pointerCursor's hyprcursor switch would reuse the XCursor theme
          # name; Nordzy ships a native hyprcursor build under its own name.
          HYPRCURSOR_THEME = "Nordzy-hyprcursors";
          HYPRCURSOR_SIZE = cursorSize;
        };

        # XCursor theme for GTK, Qt, and XWayland clients; also sets
        # XCURSOR_THEME/XCURSOR_SIZE and the GTK/dconf cursor settings.
        pointerCursor = {
          enable = true;
          name = "Nordzy-cursors";
          package = pkgs.nordzy-cursor-theme;
          size = cursorSize;
          gtk.enable = true;
        };
      };

      # Writes the GTK settings files and dconf keys pointerCursor.gtk targets.
      gtk = {
        enable = true;
        # Covers the freedesktop names Walker's menus and app entries ask for;
        # without a theme only bare hicolor app icons resolve.
        iconTheme = {
          name = "Papirus-Dark";
          package = pkgs.papirus-icon-theme;
        };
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

      xdg.configFile = {
        # UWSM sources this before starting Hyprland and exports the result
        # to systemd, so home.sessionVariables reach every graphical app
        # rather than only login shells.
        "uwsm/env".text = ''
          . "${hmCfg.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh"
        '';
        "elephant/menus/keybinds.lua".text = keybindsMenu;
        "walker/themes/nomos/style.css" = lib.mkIf themeCfg.enable { source = walkerStyle; };
      }
      // lib.mapAttrs' (
        name: menu: lib.nameValuePair "elephant/menus/${name}.toml" { source = mkSystemMenu name menu; }
      ) systemMenus;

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
            modules-left = [
              "custom/menu"
              "hyprland/workspaces"
            ];
            modules-center = [ "clock" ];
            modules-right = [
              "pulseaudio"
              "network"
              "cpu"
              "memory"
              "tray"
            ];

            # Icons only (Symbols Nerd Font glyphs, nf-* names in comments);
            # numbers live in tooltips, and cpu/memory recolour under load.
            "custom/menu" = {
              format = ""; # nf-linux-nixos
              tooltip-format = "System menu (SUPER + ALT + space)";
              on-click = "walker -m menus:nomos";
            };
            clock = {
              format = "{:%a %b %d  %H:%M}";
              tooltip-format = "<tt>{calendar}</tt>";
            };
            pulseaudio = {
              format = "{icon}";
              format-muted = "󰝟"; # nf-md-volume_mute
              # nf-md-volume_low, volume_medium, volume_high
              format-icons.default = [
                "󰕿"
                "󰖀"
                "󰕾"
              ];
              tooltip-format = "Volume {volume}% · {desc}";
              on-click = "pavucontrol";
              on-click-right = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
            };
            network = {
              format-wifi = "{icon}";
              # nf-md-wifi_strength_outline, wifi_strength_1 .. wifi_strength_4
              format-icons = [
                "󰤯"
                "󰤟"
                "󰤢"
                "󰤥"
                "󰤨"
              ];
              format-ethernet = "󰈀"; # nf-md-ethernet
              format-disconnected = "󰤮"; # nf-md-wifi_strength_off_outline
              tooltip-format-wifi = "{essid} ({signalStrength}%)\n{ipaddr}/{cidr}";
              tooltip-format-ethernet = "{ifname}: {ipaddr}/{cidr}";
              tooltip-format-disconnected = "Offline";
              on-click = tui "nmtui";
            };
            cpu = {
              format = "󰻠"; # nf-md-cpu_64_bit
              tooltip-format = "CPU {usage}%";
              states = {
                warning = 70;
                critical = 90;
              };
              on-click = tui "btop";
            };
            memory = {
              format = "󰍛"; # nf-md-memory
              tooltip-format = "Memory {used:0.1f} / {total:0.1f} GiB ({percentage}%)";
              states = {
                warning = 70;
                critical = 90;
              };
              on-click = tui "btop";
            };
            tray.spacing = 8;
          };
          style = waybarCss;
        };

        hyprlock = {
          enable = true;
          settings = {
            general.hide_cursor = true;
            # Runs alongside the password field; a no-op without a reader
            # or enrolled finger.
            auth."fingerprint:enabled" = true;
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

      systemd.user = {
        services =
          let
            triggersFor =
              prefix:
              lib.mapAttrsToList (_: file: file.source) (
                lib.filterAttrs (path: _: lib.hasPrefix prefix path) hmCfg.xdg.configFile
              );
          in
          {
            # These read their config only at startup (and HM's systemd-managed
            # Waybar has no reload hook); referencing the files in the unit
            # makes a rebuild that changes them restart the unit.
            elephant.Unit.X-Restart-Triggers = triggersFor "elephant/";
            walker.Unit.X-Restart-Triggers = triggersFor "walker/";
            waybar.Unit.X-Restart-Triggers = triggersFor "waybar/";

            # Applies the schedule at login and whenever the timer fires.
            # hyprctl exits non-zero until hyprsunset's socket is up, so retry.
            nomos-nightlight = {
              Unit = {
                Description = "Apply the night light schedule";
                After = [ "hyprsunset.service" ];
                PartOf = [ "graphical-session.target" ];
                StartLimitIntervalSec = 30;
                StartLimitBurst = 10;
              };
              Service = {
                Type = "oneshot";
                ExecStart = "${lib.getExe nightlightScript} auto";
                Restart = "on-failure";
                RestartSec = 1;
              };
              Install.WantedBy = [ "graphical-session.target" ];
            };
          };

        # Persistent catches a boundary missed while suspended.
        timers.nomos-nightlight = {
          Unit = {
            Description = "Night light schedule boundaries";
            PartOf = [ "graphical-session.target" ];
          };
          Timer = {
            OnCalendar = [
              "*-*-* ${nightStart}:00"
              "*-*-* ${nightEnd}:00"
            ];
            Persistent = true;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
      };

      services = {
        hyprpolkitagent.enable = true;

        elephant.enable = true;
        walker = {
          enable = true;
          systemd.enable = true;
          settings = {
            # Upstream's defaults plus `menus`, so typing "reboot" on
            # SUPER + space reaches the system menu's actions directly.
            providers.default = [
              "desktopapplications"
              "calc"
              "websearch"
              "menus"
            ];
          }
          // lib.optionalAttrs themeCfg.enable { theme = "nomos"; };
        };
        # Every lock path (idle, sleep, SUPER+Escape, the menu) goes through
        # `loginctl lock-session`, so hypridle alone starts hyprlock.
        hypridle = {
          enable = true;
          settings = {
            general = {
              lock_cmd = "pidof hyprlock || ${app "hyprlock"}";
              before_sleep_cmd = "loginctl lock-session";
              after_sleep_cmd = "hyprctl dispatch 'hl.dsp.dpms({ action = \"on\" })'";
            };
            listener = [
              {
                timeout = 300;
                on-timeout = "loginctl lock-session";
              }
              {
                timeout = 600;
                on-timeout = "hyprctl dispatch 'hl.dsp.dpms({ action = \"off\" })'";
                on-resume = "hyprctl dispatch 'hl.dsp.dpms({ action = \"on\" })'";
              }
            ];
          };
        };
        # Idles at identity; nomos-nightlight toggles the temperature over IPC.
        hyprsunset = {
          enable = true;
          extraArgs = [ "--identity" ];
        };
        hyprpaper = lib.mkIf (cfg.wallpaper != null) {
          enable = true;
          settings = {
            splash = false;
            # "*" avoids hyprlang dropping empty-string keys from the
            # wallpaper special category.
            wallpaper = [
              {
                monitor = "*";
                path = "${cfg.wallpaper}";
                fit_mode = "cover";
              }
            ];
          };
        };
        mako = {
          enable = true;
          settings = {
            font = "${mono.name} ${toString mono.size}";
            default-timeout = 5000;
            border-radius = 6;
            border-size = 2;
            # Toggled from the system menu (makoctl mode -t do-not-disturb).
            "mode=do-not-disturb".invisible = 1;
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
