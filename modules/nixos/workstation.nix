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

  # Restrict to English traineddata (~4 MiB) instead of bundling every language (~1 GiB).
  tesseractEng = pkgs.tesseract.override { enableLanguages = [ "eng" ]; };

  # Smart region/window/monitor picker backed by slurp: feeds visible window
  # and monitor boxes on stdin so hovering highlights windows, clicking snaps
  # to the smallest box under the pointer (including minor drag jitter < 20 px²),
  # and dragging selects any freeform region.
  captureRegionScript = pkgs.writeShellApplication {
    name = "nomos-capture-region";
    runtimeInputs = [
      config.programs.hyprland.package
      pkgs.jq
      pkgs.slurp
    ];
    text = ''
      monitors="$(hyprctl monitors -j)"
      clients="$(hyprctl clients -j)"

      rects="$(jq -rn --argjson monitors "$monitors" --argjson clients "$clients" '
        [ $monitors[]
          | select((.mirrorOf // "none") == "none")
        ] as $laid_out
        | [ $laid_out[]
            | .activeWorkspace.id,
              (.specialWorkspace.id | select(. != null and . != 0))
          ] as $visible_ws
        | (
            $laid_out[]
            | (.width / .scale | floor) as $w
            | (.height / .scale | floor) as $h
            | if (.transform == 1 or .transform == 3) then
                "\(.x),\(.y) \($h)x\($w)"
              else
                "\(.x),\(.y) \($w)x\($h)"
              end
          ),
          (
            [ $clients[]
              | select(
                  .mapped == true
                  and .hidden != true
                  and (.size[0] > 0) and (.size[1] > 0)
                  and (.workspace.id as $id | ($visible_ws | index($id)) != null)
                )
              | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"
            ]
            | unique[]
          )
      ')"

      selection="$(printf '%s\n' "$rects" | slurp \
        -b "#${hexLower dark.bg}66" \
        -c "#${hexLower dark.accent}ff" \
        -s "#${hexLower dark.accent}22" \
        -B "#00000000" \
        -w 2)" || exit 1

      # Snap tiny micro-drags (< 20 px²) to the smallest box containing the
      # click, matching slurp's own highlight precedence on overlapping boxes.
      if [[ "$selection" =~ ^(-?[0-9]+),(-?[0-9]+)[[:space:]]([0-9]+)x([0-9]+)$ ]] \
        && (( BASH_REMATCH[3] * BASH_REMATCH[4] < 20 )); then
        cx=''${BASH_REMATCH[1]}
        cy=''${BASH_REMATCH[2]}
        best=""
        best_area=0
        while IFS= read -r rect; do
          [[ "$rect" =~ ^(-?[0-9]+),(-?[0-9]+)[[:space:]]([0-9]+)x([0-9]+)$ ]] || continue
          rx=''${BASH_REMATCH[1]}
          ry=''${BASH_REMATCH[2]}
          rw=''${BASH_REMATCH[3]}
          rh=''${BASH_REMATCH[4]}
          if (( cx >= rx && cx < rx + rw && cy >= ry && cy < ry + rh )); then
            area=$(( rw * rh ))
            if [ -z "$best" ] || (( area < best_area )); then
              best="$rect"
              best_area=$area
            fi
          fi
        done <<< "$rects"
        [ -n "$best" ] && selection="$best"
      fi

      printf '%s\n' "$selection"
    '';
  };

  # Sole owner of frozen-frame capture: freezes the screen with hyprpicker
  # while nomos-capture-region picks a window, monitor, or region, then
  # saves/copies, annotates in satty, or runs English OCR to the clipboard.
  screenshotScript = pkgs.writeShellApplication {
    name = "nomos-screenshot";
    runtimeInputs = [
      captureRegionScript
      pkgs.coreutils
      pkgs.grim
      pkgs.hyprpicker
      pkgs.libnotify
      pkgs.satty
      tesseractEng
      pkgs.wl-clipboard
    ];
    text = ''
      mode="''${1:-capture}"
      case "$mode" in
        capture|--annotate|--ocr) ;;
        *)
          echo "usage: nomos-screenshot [capture|--annotate|--ocr]" >&2
          exit 64
          ;;
      esac

      freeze_pid=""
      img=""
      cleanup() {
        [ -n "$freeze_pid" ] && kill "$freeze_pid" 2>/dev/null || true
        [ -n "$img" ] && rm -f "$img" || true
      }
      trap cleanup EXIT

      hyprpicker -r -z >/dev/null 2>&1 &
      freeze_pid=$!
      sleep 0.1

      geom="$(nomos-capture-region)" || exit 0

      if [ "$mode" = "--ocr" ]; then
        img="$(mktemp --suffix=.png)"
        grim -g "$geom" "$img"
        kill "$freeze_pid" 2>/dev/null || true
        freeze_pid=""

        text="$(tesseract "$img" stdout -l eng 2>/dev/null | tr -d '\f')"
        if [ -z "''${text//[[:space:]]/}" ]; then
          notify-send -- "OCR" "No text recognized"
          exit 0
        fi
        printf '%s' "$text" | wl-copy
        preview="$(printf '%s' "$text" | tr '\n' ' ' | cut -c1-120)"
        notify-send -- "Text copied" "$preview"
        exit 0
      fi

      dir="''${XDG_PICTURES_DIR:-$HOME/Pictures}/screenshots"
      mkdir -p "$dir"
      file="$dir/$(date +%Y-%m-%d_%H-%M-%S).png"

      if [ "$mode" = "--annotate" ]; then
        img="$(mktemp --suffix=.png)"
        grim -g "$geom" "$img"
        kill "$freeze_pid" 2>/dev/null || true
        freeze_pid=""
        satty \
          --filename "$img" \
          --output-filename "$file" \
          --copy-command wl-copy \
          --early-exit all \
          --actions-on-enter save-to-clipboard \
          --save-after-copy
      else
        grim -g "$geom" - | tee "$file" | wl-copy -t image/png
        kill "$freeze_pid" 2>/dev/null || true
        freeze_pid=""
        notify-send -- "Screenshot saved" "$file"
      fi
    '';
  };

  # Toggle: the first run records a selected window, monitor, or region until
  # a second run sends SIGINT. The "Recording" notification persists so a
  # forgotten recording stays visible, then is replaced by "saved" in place.
  screenrecordScript = pkgs.writeShellApplication {
    name = "nomos-screenrecord";
    runtimeInputs = [
      captureRegionScript
      pkgs.libnotify
      pkgs.procps
      pkgs.wf-recorder
    ];
    text = ''
      if pgrep -x wf-recorder >/dev/null; then
        pkill -INT -x wf-recorder
        exit 0
      fi

      geom="$(nomos-capture-region)" || exit 0
      dir="''${XDG_VIDEOS_DIR:-$HOME/Videos}/recordings"
      mkdir -p "$dir"
      file="$dir/$(date +%Y-%m-%d_%H-%M-%S).mp4"

      id="$(notify-send --print-id --expire-time=0 "Recording" "Run again (ALT + Print) to stop")"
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
      pkgs.swayosd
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
        toggle)
          if [ -e "$state" ]; then
            off
            swayosd-client --custom-message "Night light off" --custom-icon night-light-disabled-symbolic || true
          else
            on
            swayosd-client --custom-message "Night light on" --custom-icon night-light-symbolic || true
          fi
          ;;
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

  # Sole owner of stay-awake state: holds a logind idle inhibitor in a transient
  # user unit so hypridle pauses idle timeouts while keeping manual lock and
  # suspend lock working.
  idleScript = pkgs.writeShellApplication {
    name = "nomos-idle";
    runtimeInputs = [
      config.systemd.package
      pkgs.swayosd
    ];
    text = ''
      unit="nomos-stay-awake.service"
      case "''${1:-toggle}" in
        toggle)
          if systemctl --user is-active --quiet "$unit"; then
            systemctl --user stop "$unit"
            swayosd-client --custom-message "Idle lock on" --custom-icon system-lock-screen-symbolic || true
          else
            systemd-run --user --unit="$unit" --collect --quiet \
              --property=PartOf=graphical-session.target \
              ${lib.getExe' config.systemd.package "systemd-inhibit"} \
              --what=idle --who=nomos --why="Stay awake" \
              ${lib.getExe' pkgs.coreutils "sleep"} infinity
            swayosd-client --custom-message "Stay awake on" --custom-icon video-display-symbolic || true
          fi
          systemctl --user kill --signal=SIGRTMIN+8 waybar.service 2>/dev/null || true
          ;;
        status)
          if systemctl --user is-active --quiet "$unit"; then
            printf '{"text":"󰅶","class":"awake","tooltip":"Stay awake active (click to restore idle lock)"}\n'
          else
            printf '{"text":"","class":"idle"}\n'
          fi
          ;;
        *)
          echo "usage: nomos-idle [toggle|status]" >&2
          exit 64
          ;;
      esac
    '';
  };

  dndScript = pkgs.writeShellApplication {
    name = "nomos-dnd";
    runtimeInputs = [
      pkgs.gnugrep
      pkgs.mako
      pkgs.swayosd
    ];
    text = ''
      if makoctl mode -t do-not-disturb | grep -qx do-not-disturb; then
        swayosd-client --custom-message "Do not disturb on" --custom-icon notifications-disabled-symbolic || true
      else
        swayosd-client --custom-message "Notifications on" --custom-icon preferences-system-notifications-symbolic || true
      fi
    '';
  };

  aspectToggleScript = pkgs.writeShellApplication {
    name = "nomos-aspect-toggle";
    runtimeInputs = [
      config.programs.hyprland.package
    ];
    text = ''
      hyprctl eval '
        local v = hl.get_config("layout.single_window_aspect_ratio")
        if v.x == 0 then
          hl.config({ layout = { single_window_aspect_ratio = { 4, 3 } } })
          hl.exec_cmd("${lib.getExe' pkgs.swayosd "swayosd-client"} --custom-message \"Single window: 4:3\" --custom-icon video-display-symbolic")
        else
          hl.config({ layout = { single_window_aspect_ratio = { 0, 0 } } })
          hl.exec_cmd("${lib.getExe' pkgs.swayosd "swayosd-client"} --custom-message \"Single window: full width\" --custom-icon video-display-symbolic")
        end
      ' >/dev/null
    '';
  };

  audioSwitchScript = pkgs.writeShellApplication {
    name = "nomos-audio-switch";
    runtimeInputs = [
      pkgs.gawk
      pkgs.jq
      pkgs.pipewire
      pkgs.swayosd
      pkgs.wireplumber
    ];
    text = ''
      current_id="$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk 'NR == 1 { gsub(/,/, "", $2); print $2 }' || true)"
      next="$(pw-dump | jq -r --argjson cur "''${current_id:-0}" '
        [ .[]
          | select(.type == "PipeWire:Interface:Node" and .info.props."media.class" == "Audio/Sink")
        ]
        | sort_by(.id)
        | if length == 0 then empty
          else
            ((map(.id) | index($cur)) // -1) as $i
            | .[($i + 1) % length]
            | "\(.id)\t\(.info.props."node.description" // .info.props."node.name")"
          end
      ')"

      [ -n "$next" ] || exit 0
      IFS=$'\t' read -r next_id next_desc <<< "$next"
      wpctl set-default "$next_id"
      swayosd-client --custom-message "$next_desc" --custom-icon audio-speakers-symbolic || true
    '';
  };

  # External monitors have no kernel backlight, so brightness goes over
  # DDC/CI (VCP 0x10). Takes a signed step in percent, e.g. +5 or -5.
  # A DDC write takes ~150 ms (plus ~350 ms to detect the bus), so presses
  # only move a cached target and show the OSD; one writer applies the
  # latest target, coalescing key repeat into as few writes as it can.
  brightnessScript = pkgs.writeShellApplication {
    name = "nomos-brightness";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.ddcutil
      pkgs.gawk
      pkgs.swayosd
      pkgs.util-linux
    ];
    text = ''
      step="''${1:?usage: nomos-brightness <+N|-N>}"
      state="$XDG_RUNTIME_DIR/nomos-brightness"
      mkdir -p "$state"

      ddc() {
        ddcutil --bus "$(cat "$state/bus")" --skip-ddc-checks "$@"
      }

      exec 8>"$state/target.lock"
      flock 8
      if [ ! -s "$state/bus" ]; then
        ddcutil detect --brief | awk '/I2C bus:/ { sub("/dev/i2c-", "", $3); print $3; exit }' > "$state/bus"
      fi
      # Re-read after 30 s idle in case the monitor's own buttons changed it.
      # --brief prints "VCP 10 C <current> <max>".
      if [ ! -s "$state/target" ] || (( $(date +%s) - $(stat -c %Y "$state/target") > 30 )); then
        ddc getvcp 10 --brief | awk '{ print $4, $5 }' > "$state/target"
      fi
      read -r cur max < "$state/target"
      next=$(( cur + step ))
      (( next < 0 )) && next=0
      (( next > max )) && next=$max
      echo "$next $max" > "$state/target"
      flock -u 8

      progress="$(( next * 100 / max ))"
      swayosd-client \
        --custom-icon display-brightness-symbolic \
        --custom-progress "$(printf '%d.%02d' $(( progress / 100 )) $(( progress % 100 )))" \
        --custom-progress-text "$progress%" || true

      # Writer: whoever holds the lock applies targets until they stop
      # changing; re-checking after unlock catches a press that arrived
      # while this run was about to exit.
      exec 9>"$state/writer.lock"
      applied=""
      while flock -n 9; do
        while read -r want _ < "$state/target" && [ "$want" != "$applied" ]; do
          if ! ddc --noverify setvcp 10 "$want"; then
            rm -f "$state/bus"
            exit 1
          fi
          applied="$want"
        done
        flock -u 9
        read -r want _ < "$state/target"
        [ "$want" = "$applied" ] && exit 0
      done
    '';
  };

  # Opens a new Ghostty window in the focused terminal's shell directory when
  # passed its window PID, falling back to $HOME for non-terminal windows.
  terminalScript = pkgs.writeShellApplication {
    name = "nomos-terminal";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.ghostty
      pkgs.uwsm
    ];
    text = ''
      pid="''${1:-}"
      cwd="$HOME"

      if [ -n "$pid" ] && [ -d "/proc/$pid" ]; then
        shell_pid=""
        for f in /proc/"$pid"/task/*/children; do
          [ -r "$f" ] || continue
          children=()
          read -ra children < "$f" 2>/dev/null || continue
          for child in "''${children[@]}"; do
            [ -r "/proc/$child/stat" ] || continue
            # Only inherit from a session leader on a controlling tty, ignoring
            # non-terminal subprocesses.
            stat="$(cat "/proc/$child/stat" 2>/dev/null)" || continue
            rest="''${stat##*) }"
            read -r _ _ _ session tty_nr _ <<< "$rest"
            if [ "$session" = "$child" ] && [ "$tty_nr" != "0" ]; then
              if [ -z "$shell_pid" ] || [ "$child" -gt "$shell_pid" ]; then
                shell_pid="$child"
              fi
            fi
          done
        done

        if [ -n "$shell_pid" ]; then
          candidate="$(readlink -f "/proc/$shell_pid/cwd" 2>/dev/null || true)"
          if [ -d "$candidate" ]; then
            cwd="$candidate"
          fi
        fi
      fi

      exec uwsm app -- ghostty --gtk-single-instance=false --working-directory="$cwd"
    '';
  };

  # Focuses an existing window whose class matches the first argument (regex,
  # case-insensitive), or launches the remaining arguments under UWSM.
  focusOrLaunchScript = pkgs.writeShellApplication {
    name = "nomos-focus-or-launch";
    runtimeInputs = [
      config.programs.hyprland.package
      pkgs.jq
      pkgs.uwsm
    ];
    text = ''
      if [ "$#" -lt 2 ]; then
        echo "usage: nomos-focus-or-launch <class-regex> <command> [args...]" >&2
        exit 64
      fi

      pattern="$1"
      shift

      addr="$(hyprctl clients -j | jq -r --arg p "$pattern" '
        first(.[] | select((.class // "") | test($p; "i")) | .address) // empty
      ')"
      if [ -n "$addr" ]; then
        exec hyprctl dispatch "hl.dsp.focus({ window = \"address:$addr\" })"
      fi

      exec uwsm app -- "$@"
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
  # A menu row is the single owner of its command: `withKeys` also binds it
  # in Hyprland (menuActionBinds) and shows the shortcut under the row.
  action = text: icon: run: {
    inherit text icon run;
    keys = [ ];
  };
  withKeys = keys: entry: entry // { inherit keys; };
  submenu = text: icon: menu: {
    inherit text icon;
    submenu = menu;
  };

  toLua = lib.generators.toLua { multiline = false; };
  # XKB evdev maps F13-F16 to these keysyms.
  keyLabel =
    lib.replaceStrings
      [ "XF86Tools" "XF86Launch5" "XF86Launch6" "XF86Launch7" "XF86AudioMute" ]
      [
        "F13"
        "F14"
        "F15"
        "F16"
        "Mute"
      ];

  # Omarchy-style nested system menu on SUPER + space: one Elephant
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

    # Capture lives on the Print key family, like Omarchy.
    capture.entries = [
      (withKeys [ "Print" ] (action "Screenshot" "applets-screenshooter" (lib.getExe screenshotScript)))
      (withKeys [ "SHIFT + Print" ] (
        action "Annotate screenshot" "edit-select" (app "${lib.getExe screenshotScript} --annotate")
      ))
      (withKeys [ "CTRL + Print" ] (
        action "Extract text (OCR)" "edit-find-replace" "${lib.getExe screenshotScript} --ocr"
      ))
      (withKeys [ "ALT + Print" ] (
        action "Record screen (start/stop)" "media-record" (app (lib.getExe screenrecordScript))
      ))
      (withKeys [ "SUPER + Print" ] (action "Colour picker" "color-picker" (app "hyprpicker --autocopy")))
    ];

    toggle.entries = [
      (withKeys [ "SUPER + SHIFT + space" ] (
        action "Top bar" "preferences-desktop-display"
          "systemctl --user kill --signal=SIGUSR1 waybar.service"
      ))
      (withKeys [ "SUPER + CTRL + ALT + comma" ] (
        action "Do not disturb" "notification-disabled" (lib.getExe dndScript)
      ))
      (withKeys [ "SUPER + CTRL + N" ] (
        action "Night light" "redshift" "${lib.getExe nightlightScript} toggle"
      ))
      (withKeys [ "SUPER + CTRL + I" ] (
        action "Stay awake" "preferences-desktop-screensaver" "${lib.getExe idleScript} toggle"
      ))
      (withKeys [ "SUPER + CTRL + BackSpace" ] (
        action "Single-window aspect cap" "video-display" (lib.getExe aspectToggleScript)
      ))
    ];

    setup.entries = [
      (withKeys [ "SUPER + CTRL + A" ] (
        action "Audio" "audio-volume-high"
          "${lib.getExe focusOrLaunchScript} '^org\\.pulseaudio\\.pavucontrol$' pavucontrol"
      ))
      (
        withKeys [ "XF86Launch5" "SHIFT + XF86AudioMute" ] (
          action "Switch audio output" "audio-speakers" (lib.getExe audioSwitchScript)
        )
        // {
          locked = true;
        }
      )
      (withKeys [ "SUPER + CTRL + B" ] (
        action "Bluetooth" "bluetooth"
          "${lib.getExe focusOrLaunchScript} '^\\.blueman-manager-wrapped$' blueman-manager"
      ))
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

    # Opened directly by SUPER + Escape; Lock stays first so Escape, Enter locks.
    power.name_pretty = "System";
    power.entries = [
      (withKeys [ "SUPER + CTRL + L" "XF86Launch7" ] (
        action "Lock" "system-lock-screen" "loginctl lock-session"
      ))
      (action "Log out" "system-log-out" "uwsm stop")
      (action "Suspend" "system-suspend" "systemctl suspend")
      (action "Reboot" "system-reboot" "systemctl reboot")
      (action "Shut down" "system-shutdown" "systemctl poweroff")
      (withKeys [ "SUPER + SHIFT + T" ] (
        action "Activity monitor" "utilities-system-monitor" (tui "btop")
      ))
    ];
  };

  menuEntry =
    entry:
    if entry ? submenu then
      entry
    else
      {
        inherit (entry) text icon;
        actions.run = entry.run;
      }
      // lib.optionalAttrs (entry.keys != [ ]) {
        subtext = lib.concatMapStringsSep "  or  " keyLabel entry.keys;
      };

  menuActionBinds = lib.concatMapStrings (
    entry:
    lib.concatMapStrings (key: ''
      hl.bind(${toLua key}, hl.dsp.exec_cmd(${toLua entry.run}), ${
        toLua (
          { description = entry.text; } // lib.optionalAttrs (entry.locked or false) { locked = true; }
        )
      })
    '') entry.keys
  ) (lib.concatMap (menu: lib.filter (entry: entry ? run) menu.entries) (lib.attrValues systemMenus));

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
      // {
        entries = map menuEntry menu.entries;
      }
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

  swayosdStyle = pkgs.writeText "swayosd-nomos.css" ''
    window#osd {
      border-radius: 6px;
      border: 2px solid ${dark.accent};
      background: ${dark.bg};
    }

    window#osd #container {
      margin: 12px 16px;
    }

    window#osd image,
    window#osd label {
      color: ${dark.fg};
      font-family: "${mono.name}", "Symbols Nerd Font", monospace;
      font-size: ${toString mono.size}px;
    }

    window#osd progressbar:disabled,
    window#osd image:disabled {
      opacity: 0.45;
    }

    window#osd progressbar,
    window#osd segmentedprogress {
      min-height: 6px;
      border-radius: 3px;
      background: transparent;
      border: none;
    }

    window#osd trough,
    window#osd segment {
      min-height: inherit;
      border-radius: inherit;
      border: none;
      background: ${dark.border};
    }

    window#osd progress,
    window#osd segment.active {
      min-height: inherit;
      border-radius: inherit;
      border: none;
      background: ${dark.accent};
    }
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
        resize_on_border = true,
        extend_border_grab_area = 8,
        hover_icon_on_border = true,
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

      group = {
        col = {
          border_active = "rgba(${hexLower dark.accent}ee)",
          border_inactive = "rgba(${hexLower dark.border}aa)",
        },
        groupbar = {
          font_family = "${mono.name}",
          font_size = ${toString mono.size},
          font_weight_active = "bold",
          font_weight_inactive = "normal",
          height = 20,
          indicator_height = 2,
          indicator_gap = 2,
          gaps_in = 4,
          gaps_out = 0,
          text_color = "rgb(${hexLower dark.fg})",
          text_color_inactive = "rgb(${hexLower dark.dim})",
          col = {
            active = "rgba(${hexLower dark.surface}ee)",
            inactive = "rgba(${hexLower dark.bg}cc)",
          },
          gradients = true,
          gradient_rounding = 4,
          gradient_round_only_edges = false,
        },
      },

      animations = {
        enabled = true,
      },

      dwindle = {
        preserve_split = true,
        force_split = 2,
      },

      scrolling = {
        column_width = 0.5,
        fullscreen_on_one_column = true,
      },

      input = {
        kb_layout = "us",
        follow_mouse = 1,
        numlock_by_default = true,
        -- Match the Macs (modules/darwin/workstation.nix), which count in 15 ms
        -- ticks: InitialKeyRepeat = 10 -> 150 ms, KeyRepeat = 1 -> ~67/s.
        repeat_delay = 150,
        repeat_rate = 67,
      },

      misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        background_color = "rgb(${hexLower dark.bg})",
        focus_on_activate = true,
        on_focus_under_fullscreen = 1,
        key_press_enables_dpms = true,
        mouse_move_enables_dpms = true,
        allow_session_lock_restore = true,
      },

      cursor = {
        hide_on_key_press = true,
      },

      binds = {
        hide_special_on_workspace_change = true,
      },

      ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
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
    hl.animation({ leaf = "zoomFactor",       enabled = true, speed = 3,   bezier = "out" })

    local mod = "SUPER"

    -- Rule-applied tags carry a trailing "*"; strip it when checking.
    local function has_tag(win, name)
      for _, tag in ipairs(win and win.tags or {}) do
        if tag:gsub("%*$", "") == name then
          return true
        end
      end
      return false
    end

    -- Split synthetic key down/up with a brief timer so modifier state never sticks,
    -- pinning both halves to the focused window so rapid focus changes don't leak key-up.
    local function dispatch_shortcut(mods, key)
      local win = hl.get_active_window()
      if not win then
        return
      end
      hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down", window = win }))
      hl.timer(function()
        hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up", window = win }))
      end, { timeout = 50, type = "oneshot" })
    end

    local function send_shortcut(mods, key)
      return function()
        dispatch_shortcut(mods, key)
      end
    end

    local function clipboard_key(key)
      return function()
        local mods = has_tag(hl.get_active_window(), "terminal") and "CTRL SHIFT" or "CTRL"
        dispatch_shortcut(mods, key)
      end
    end

    local function toggle_pop()
      local win = hl.get_active_window()
      if not win then
        return
      end

      if win.pinned then
        hl.dispatch(hl.dsp.window.pin({ window = win }))
        hl.dispatch(hl.dsp.window.float({ action = "off", window = win }))
        hl.dispatch(hl.dsp.window.tag({ tag = "-pop", window = win }))
        return
      end

      local w, h = 1280, 840
      local mon = win.monitor
      if mon and mon.scale and mon.scale > 0 then
        local mw, mh = mon.width / mon.scale, mon.height / mon.scale
        if (mon.transform or 0) % 2 == 1 then
          mw, mh = mh, mw
        end
        w = math.min(w, math.floor(mw * 0.65))
        h = math.min(h, math.floor(mh * 0.7))
      end

      if not win.floating then
        hl.dispatch(hl.dsp.window.float({ action = "on", window = win }))
      end
      hl.dispatch(hl.dsp.window.resize({ x = w, y = h, relative = false, window = win }))
      hl.dispatch(hl.dsp.window.center({ window = win }))
      hl.dispatch(hl.dsp.window.pin({ window = win }))
      hl.dispatch(hl.dsp.window.tag({ tag = "+pop", window = win }))
    end

    -- Re-center popped windows when moved onto another monitor so they don't
    -- land off-center at the previous monitor's offset.
    hl.on("window.move_to_workspace", function(win, ws)
      if not (win and ws and win.monitor and ws.monitor) then
        return
      end
      if win.monitor.id == ws.monitor.id or not has_tag(win, "pop") then
        return
      end
      local target = "address:" .. win.address
      hl.timer(function()
        hl.dispatch(hl.dsp.window.center({ window = target }))
      end, { timeout = 1, type = "oneshot" })
    end)

    -- Every bind carries a description: the Keybindings menu (SUPER + /) lists them.

    -- Omarchy's modifier layers: SUPER + CTRL opens menus and settings,
    -- SUPER + SHIFT launches apps, and the Print key family captures.

    -- Discovery (Walker; type ; in the launcher to list every provider)
    hl.bind(mod .. " + space", hl.dsp.exec_cmd("walker -m menus:nomos"), { description = "Menu" })
    hl.bind(mod .. " + ALT + space", hl.dsp.exec_cmd("walker"), { description = "Launcher" })
    hl.bind(mod .. " + Escape", hl.dsp.exec_cmd("walker -m menus:power"), { description = "System menu" })
    hl.bind(mod .. " + CTRL + C", hl.dsp.exec_cmd("walker -m menus:capture"), { description = "Capture menu" })
    hl.bind(mod .. " + CTRL + O", hl.dsp.exec_cmd("walker -m menus:toggle"), { description = "Toggle menu" })
    hl.bind(mod .. " + slash", hl.dsp.exec_cmd("walker -m menus:keybinds"), { description = "Keybinding cheatsheet" })
    hl.bind(mod .. " + CTRL + V", hl.dsp.exec_cmd("walker -m clipboard"), { description = "Clipboard history" })
    hl.bind(mod .. " + CTRL + E", hl.dsp.exec_cmd("walker -m symbols"), { description = "Emoji & symbols" })

    -- Menu actions with shortcuts (generated from systemMenus)
    ${menuActionBinds}

    -- Universal clipboard (Ctrl+Shift in terminals, Ctrl elsewhere)
    hl.bind(mod .. " + C", clipboard_key("C"), { description = "Copy" })
    hl.bind(mod .. " + V", clipboard_key("V"), { description = "Paste" })
    hl.bind(mod .. " + X", send_shortcut("CTRL", "X"), { description = "Cut" })
    hl.bind(mod .. " + A", send_shortcut("CTRL", "A"), { description = "Select all" })

    -- Apps
    hl.bind(mod .. " + Return", function()
      local win = hl.get_active_window()
      if win and win.pid and win.pid > 0 and has_tag(win, "terminal") then
        hl.exec_cmd("${lib.getExe terminalScript} " .. win.pid)
      else
        hl.exec_cmd("${lib.getExe terminalScript}")
      end
    end, { description = "Terminal (inherit CWD)" })
    hl.bind(mod .. " + SHIFT + Return", hl.dsp.exec_cmd("${app "brave"}"), { description = "Browser" })
    hl.bind(mod .. " + SHIFT + B", hl.dsp.exec_cmd("${app "brave"}"), { description = "Browser" })
    hl.bind(mod .. " + SHIFT + F", hl.dsp.exec_cmd("walker -m files"), { description = "Files" })
    hl.bind(mod .. " + SHIFT + N", hl.dsp.exec_cmd("${app "ghostty -e ${editor}"}"), { description = "Editor" })

    -- Dedicated extra keys (XKB evdev maps F13-F16 to XF86Tools/Launch5-7)
    hl.bind("XF86Calculator", hl.dsp.exec_cmd("walker -m calc"), { description = "Calculator" })
    hl.bind("XF86Tools", hl.dsp.exec_cmd("walker -m calc"), { description = "Calculator (F13)" })
    hl.bind("XF86Launch6", hl.dsp.exec_cmd("swayosd-client --input-volume mute-toggle"), { locked = true, description = "Mute microphone (F15)" })

    -- Window management
    hl.bind(mod .. " + W", hl.dsp.window.close(), { description = "Close window" })
    hl.bind(mod .. " + Q", hl.dsp.window.close(), { description = "Close window" })
    hl.bind(mod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }), { description = "Toggle fullscreen" })
    hl.bind(mod .. " + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized" }), { description = "Toggle maximize" })
    hl.bind(mod .. " + CTRL + F", hl.dsp.window.fullscreen_state({ internal = 0, client = 2, action = "toggle" }), { description = "Toggle tiled fullscreen" })
    hl.bind(mod .. " + T", hl.dsp.window.float({ action = "toggle" }), { description = "Toggle floating" })
    hl.bind(mod .. " + O", toggle_pop, { description = "Pop window out (float & pin)" })
    hl.bind(mod .. " + P", hl.dsp.layout("togglesplit"), { description = "Toggle split direction" })
    hl.bind(mod .. " + BackSpace", function()
      local ws = hl.get_active_workspace()
      if not ws or not ws.id or ws.id < 1 then
        return
      end
      local next_layout = ws.tiled_layout == "scrolling" and "dwindle" or "scrolling"
      hl.workspace_rule({ workspace = tostring(ws.id), layout = next_layout })
      local icon = next_layout == "scrolling" and "view-dual-symbolic" or "view-grid-symbolic"
      local label = next_layout == "scrolling" and "Scrolling layout" or "Dwindle layout"
      hl.exec_cmd("swayosd-client --custom-message '" .. label .. "' --custom-icon " .. icon)
    end, { description = "Toggle workspace layout (dwindle/scrolling)" })

    -- Focus, swap, and group moves (Vim keys + arrows)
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
      hl.bind(mod .. " + ALT + " .. d[1], hl.dsp.window.move({ into_group = d[2] }), { description = "Move into group " .. d[2] })
    end

    -- Cycle windows on the active workspace. Going backward lowers the outgoing
    -- window instead of raising the target: bring_to_top moves the window to
    -- the end of the cycle list, which would ping-pong backward cycling.
    hl.bind("ALT + Tab", function()
      hl.dispatch(hl.dsp.window.cycle_next())
      hl.dispatch(hl.dsp.window.bring_to_top())
    end, { description = "Cycle next window" })
    hl.bind("ALT + SHIFT + Tab", function()
      hl.dispatch(hl.dsp.window.alter_zorder({ mode = "bottom" }))
      hl.dispatch(hl.dsp.window.cycle_next({ next = false }))
    end, { description = "Cycle previous window" })

    -- Window groups (tabs)
    hl.bind(mod .. " + G", hl.dsp.group.toggle(), { description = "Toggle window group" })
    hl.bind(mod .. " + ALT + G", hl.dsp.window.move({ out_of_group = true }), { description = "Remove window from group" })
    hl.bind(mod .. " + ALT + Tab", hl.dsp.group.next(), { description = "Next window in group" })
    hl.bind(mod .. " + ALT + SHIFT + Tab", hl.dsp.group.prev(), { description = "Previous window in group" })
    hl.bind(mod .. " + bracketright", hl.dsp.group.next(), { description = "Next window in group" })
    hl.bind(mod .. " + bracketleft", hl.dsp.group.prev(), { description = "Previous window in group" })

    -- Keyboard resizing (100 px steps; ALT for 25 px fine steps, CTRL for 300 px)
    hl.bind(mod .. " + CTRL + minus", hl.dsp.window.resize({ x = -300, y = 0, relative = true }), { repeating = true, description = "Shrink window width (large)" })
    hl.bind(mod .. " + CTRL + equal", hl.dsp.window.resize({ x = 300, y = 0, relative = true }), { repeating = true, description = "Expand window width (large)" })
    hl.bind(mod .. " + CTRL + SHIFT + minus", hl.dsp.window.resize({ x = 0, y = -300, relative = true }), { repeating = true, description = "Shrink window height (large)" })
    hl.bind(mod .. " + CTRL + SHIFT + equal", hl.dsp.window.resize({ x = 0, y = 300, relative = true }), { repeating = true, description = "Expand window height (large)" })
    hl.bind(mod .. " + minus", hl.dsp.window.resize({ x = -100, y = 0, relative = true }), { repeating = true, description = "Shrink window width" })
    hl.bind(mod .. " + equal", hl.dsp.window.resize({ x = 100, y = 0, relative = true }), { repeating = true, description = "Expand window width" })
    hl.bind(mod .. " + SHIFT + minus", hl.dsp.window.resize({ x = 0, y = -100, relative = true }), { repeating = true, description = "Shrink window height" })
    hl.bind(mod .. " + SHIFT + equal", hl.dsp.window.resize({ x = 0, y = 100, relative = true }), { repeating = true, description = "Expand window height" })
    hl.bind(mod .. " + ALT + minus", hl.dsp.window.resize({ x = -25, y = 0, relative = true }), { repeating = true, description = "Shrink window width (fine)" })
    hl.bind(mod .. " + ALT + equal", hl.dsp.window.resize({ x = 25, y = 0, relative = true }), { repeating = true, description = "Expand window width (fine)" })
    hl.bind(mod .. " + SHIFT + ALT + minus", hl.dsp.window.resize({ x = 0, y = -25, relative = true }), { repeating = true, description = "Shrink window height (fine)" })
    hl.bind(mod .. " + SHIFT + ALT + equal", hl.dsp.window.resize({ x = 0, y = 25, relative = true }), { repeating = true, description = "Expand window height (fine)" })

    -- Workspaces 1..10 & cycling
    for i = 1, 10 do
      local key = i % 10
      hl.bind(mod .. " + " .. key, hl.dsp.focus({ workspace = i }), { description = "Go to workspace " .. i })
      hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }), { description = "Move window to workspace " .. i })
      hl.bind(mod .. " + SHIFT + ALT + " .. key, hl.dsp.window.move({ workspace = i, follow = false }), { description = "Move window silently to workspace " .. i })
    end
    hl.bind(mod .. " + Tab", hl.dsp.focus({ workspace = "m+1" }), { description = "Next workspace" })
    hl.bind(mod .. " + SHIFT + Tab", hl.dsp.focus({ workspace = "m-1" }), { description = "Previous workspace" })
    hl.bind(mod .. " + CTRL + Tab", hl.dsp.focus({ workspace = "previous_per_monitor" }), { description = "Former workspace" })
    hl.bind(mod .. " + mouse_down", hl.dsp.focus({ workspace = "m+1" }), { description = "Next workspace (scroll)" })
    hl.bind(mod .. " + mouse_up", hl.dsp.focus({ workspace = "m-1" }), { description = "Previous workspace (scroll)" })

    -- Scratchpad special workspace
    hl.bind(mod .. " + S", hl.dsp.workspace.toggle_special("scratchpad"), { description = "Toggle scratchpad" })
    hl.bind(mod .. " + ALT + S", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }), { description = "Move window to scratchpad" })

    -- Screen zoom
    hl.bind(mod .. " + CTRL + Z", function()
      local zoom = hl.get_config("cursor.zoom_factor") or 1
      hl.config({ cursor = { zoom_factor = zoom + 0.5 } })
    end, { description = "Zoom in" })
    hl.bind(mod .. " + CTRL + ALT + Z", function()
      hl.config({ cursor = { zoom_factor = 1 } })
    end, { description = "Reset zoom" })

    -- Notifications (mako)
    hl.bind(mod .. " + comma", hl.dsp.exec_cmd("makoctl dismiss"), { description = "Dismiss notification" })
    hl.bind(mod .. " + SHIFT + comma", hl.dsp.exec_cmd("makoctl dismiss --all"), { description = "Dismiss all notifications" })
    hl.bind(mod .. " + ALT + comma", hl.dsp.exec_cmd("makoctl restore"), { description = "Restore last notification" })
    hl.bind(mod .. " + CTRL + comma", hl.dsp.exec_cmd("makoctl invoke"), { description = "Invoke notification action" })

    -- Mouse move/resize
    hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Drag window" })
    hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize window" })

    -- Audio & media keys (SwayOSD)
    hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("swayosd-client --output-volume raise --max-volume 100"), { locked = true, repeating = true, description = "Volume up" })
    hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("swayosd-client --output-volume lower"), { locked = true, repeating = true, description = "Volume down" })
    hl.bind("ALT + XF86AudioRaiseVolume", hl.dsp.exec_cmd("swayosd-client --output-volume +1 --max-volume 100"), { locked = true, repeating = true, description = "Volume up (fine)" })
    hl.bind("ALT + XF86AudioLowerVolume", hl.dsp.exec_cmd("swayosd-client --output-volume -1"), { locked = true, repeating = true, description = "Volume down (fine)" })
    hl.bind("XF86AudioMute", hl.dsp.exec_cmd("swayosd-client --output-volume mute-toggle"), { locked = true, description = "Mute output" })
    hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("swayosd-client --input-volume mute-toggle"), { locked = true, description = "Mute microphone" })
    hl.bind("XF86AudioNext", hl.dsp.exec_cmd("swayosd-client --playerctl next"), { locked = true, description = "Next track" })
    hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("swayosd-client --playerctl prev"), { locked = true, description = "Previous track" })
    hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("swayosd-client --playerctl play-pause"), { locked = true, description = "Play/pause" })
    hl.bind("XF86AudioPause", hl.dsp.exec_cmd("swayosd-client --playerctl play-pause"), { locked = true, description = "Play/pause" })
    hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("${lib.getExe brightnessScript} +5"), { locked = true, repeating = true, description = "Brightness up" })
    hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("${lib.getExe brightnessScript} -5"), { locked = true, repeating = true, description = "Brightness down" })
    -- The Keychron knob sends volume keys; CTRL turns it into brightness.
    hl.bind("CTRL + XF86AudioRaiseVolume", hl.dsp.exec_cmd("${lib.getExe brightnessScript} +5"), { locked = true, repeating = true, description = "Brightness up (knob)" })
    hl.bind("CTRL + XF86AudioLowerVolume", hl.dsp.exec_cmd("${lib.getExe brightnessScript} -5"), { locked = true, repeating = true, description = "Brightness down (knob)" })

    -- Baseline window & layer rules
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
      name = "tag-terminals",
      match = { class = "^(com\\.mitchellh\\.ghostty|Alacritty|kitty|foot)$" },
      tag = "+terminal",
    })

    hl.window_rule({
      name = "float-utilities",
      match = { class = "^(org\\.pulseaudio\\.pavucontrol|\\.blueman-manager-wrapped|com\\.gabm\\.satty)$" },
      float = true,
      center = true,
    })

    hl.window_rule({
      name = "float-portals",
      match = { class = "^(xdg-desktop-portal-gtk|org\\.freedesktop\\.impl\\.portal\\.desktop\\..*)$" },
      float = true,
      center = true,
      size = "875 600",
    })

    hl.window_rule({
      name = "pip-overlay",
      match = { title = "^Picture.?in.?[Pp]icture$" },
      float = true,
      pin = true,
      size = "600 338",
      keep_aspect_ratio = true,
      border_size = 0,
      move = "(monitor_w-window_w-40) (monitor_h*0.04)",
    })

    hl.window_rule({
      name = "hide-screenshare-indicator",
      match = { title = "^.*is sharing (your screen|a window)\\.$" },
      workspace = "special silent",
    })

    hl.layer_rule({
      name = "no-anim-selection",
      match = { namespace = "selection" },
      no_anim = true,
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
    #custom-idle,
    #custom-menu {
      font-size: ${toString (mono.size + 3)}px;
    }

    #custom-idle.awake {
      padding: 0 10px;
      color: ${ansi dark 3};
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

    # DDC/CI monitor control for nomos-brightness. ddcutil's udev rule tags
    # display I2C buses `uaccess`, so the seat user needs no i2c group.
    boot.kernelModules = [ "i2c-dev" ];
    services.udev.packages = [ pkgs.ddcutil ];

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
            # Give each window its own PID so SUPER + Return resolves the
            # focused terminal's shell directory reliably.
            gtk-single-instance = false;
          }
          // lib.optionalAttrs themeCfg.enable (
            {
              font-family = mono.name;
              font-size = lib.mkDefault mono.size;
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
              "custom/idle"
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
              tooltip-format = "Menu (SUPER + space)";
              on-click = "walker -m menus:nomos";
            };
            "custom/idle" = {
              exec = "${lib.getExe idleScript} status";
              return-type = "json";
              interval = 30;
              signal = 8;
              on-click = "${lib.getExe idleScript} toggle";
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
              on-click = "${lib.getExe focusOrLaunchScript} '^org\\.pulseaudio\\.pavucontrol$' pavucontrol";
              on-click-middle = lib.getExe audioSwitchScript;
              on-click-right = "swayosd-client --output-volume mute-toggle";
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

        swayosd = {
          enable = true;
          stylePath = lib.mkIf themeCfg.enable swayosdStyle;
        };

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
