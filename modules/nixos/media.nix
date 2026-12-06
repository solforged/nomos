{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.nixos.media;
  workstationCfg = config.nomos.nixos.workstation;
  themeCfg = config.nomos.theme;

  dark = themeCfg.palette.dark;
  mono = themeCfg.font.mono;
  hex = c: lib.removePrefix "#" c;
  ansi = p: idx: builtins.elemAt p.ansi idx;

  # Electron does not infer gnome-libsecret under XDG_CURRENT_DESKTOP=Hyprland;
  # symlinkJoin avoids rebuilding signal-desktop from source.
  signalDesktop = pkgs.symlinkJoin {
    name = "signal-desktop";
    paths = [ pkgs.signal-desktop ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/signal-desktop" \
        --add-flags "--password-store=gnome-libsecret"
    '';
  };
in
{
  options.nomos.nixos.media = {
    enable = lib.mkEnableOption "NixOS reading, reference, media viewers/CLI tools, Obsidian, and Signal";
  };

  config = lib.mkIf cfg.enable {
    # Zotero 10 bundles Firefox ESR 140 (EOL upstream); remove once nixpkgs
    # updates Zotero to a newer ESR runtime.
    nixpkgs.config.permittedInsecurePackages = [
      "firefox-esr-140-bin-unwrapped-140.17.0esr"
    ];

    # Signal Desktop stores its database key via org.freedesktop.secrets; on a
    # standalone Hyprland/greetd session there is no DE keyring unless enabled.
    services.gnome.gnome-keyring.enable = true;

    security.pam.services = {
      greetd.enableGnomeKeyring = lib.mkIf config.services.greetd.enable true;
      hyprlock.enableGnomeKeyring = lib.mkIf config.nomos.nixos.workstation.enable true;
    };

    home-manager.users.${host.user} = {
      home.packages = [
        pkgs.calibre
        pkgs.ffmpeg
        pkgs.obsidian
        signalDesktop
        pkgs.yt-dlp
        pkgs.zotero
      ];

      wayland.windowManager.hyprland.extraConfig = lib.mkIf workstationCfg.enable (
        lib.mkAfter ''
          -- Media window rules (modules/nixos/media.nix).
          hl.window_rule({
            name = "mpv-idle-inhibit",
            match = { class = "^mpv$" },
            idle_inhibit = "fullscreen",
          })
        ''
      );

      programs = {
        mpv = {
          enable = true;
          scripts = [ pkgs.mpvScripts.mpris ];
          config = {
            hwdec = "auto-safe";
            vo = "gpu-next";
            gpu-context = "wayland";
          };
        };

        imv = {
          enable = true;
          settings = lib.mkIf themeCfg.enable {
            options.background = hex dark.bg;
          };
        };

        zathura = {
          enable = true;
          options = {
            selection-clipboard = "clipboard";
            statusbar-home-tilde = true;
            window-title-basename = true;
          }
          // lib.optionalAttrs themeCfg.enable {
            font = "${mono.name} ${toString mono.size}";
            default-bg = dark.bg;
            default-fg = dark.fg;
            statusbar-bg = dark.surface;
            statusbar-fg = dark.fg;
            inputbar-bg = dark.surface;
            inputbar-fg = dark.fg;
            notification-bg = dark.surface;
            notification-fg = dark.fg;
            notification-error-bg = ansi dark 1;
            notification-error-fg = dark.fg;
            notification-warning-bg = ansi dark 3;
            notification-warning-fg = dark.bg;
            highlight-color = dark.accent;
            highlight-active-color = ansi dark 3;
            completion-bg = dark.surface;
            completion-fg = dark.fg;
            completion-highlight-bg = dark.accent;
            completion-highlight-fg = dark.bg;
            # Recolor stays off by default (toggle with Ctrl-r) so figures render accurately.
            recolor-lightcolor = dark.bg;
            recolor-darkcolor = dark.fg;
          };
        };
      };

      xdg.mimeApps = {
        enable = true;
        defaultApplications = {
          "application/pdf" = "org.pwmt.zathura.desktop";
          "application/postscript" = "org.pwmt.zathura.desktop";
          "image/vnd.djvu" = "org.pwmt.zathura.desktop";

          "image/avif" = "imv.desktop";
          "image/bmp" = "imv.desktop";
          "image/gif" = "imv.desktop";
          "image/jpeg" = "imv.desktop";
          "image/jxl" = "imv.desktop";
          "image/png" = "imv.desktop";
          "image/svg+xml" = "imv.desktop";
          "image/tiff" = "imv.desktop";
          "image/webp" = "imv.desktop";

          "video/mp4" = "mpv.desktop";
          "video/mpeg" = "mpv.desktop";
          "video/ogg" = "mpv.desktop";
          "video/quicktime" = "mpv.desktop";
          "video/webm" = "mpv.desktop";
          "video/x-matroska" = "mpv.desktop";
          "video/x-msvideo" = "mpv.desktop";

          "audio/aac" = "mpv.desktop";
          "audio/flac" = "mpv.desktop";
          "audio/mp4" = "mpv.desktop";
          "audio/mpeg" = "mpv.desktop";
          "audio/ogg" = "mpv.desktop";
          "audio/opus" = "mpv.desktop";
          "audio/wav" = "mpv.desktop";
        };
      };
    };
  };
}
