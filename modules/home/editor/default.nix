{
  config,
  host,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.editor;
  herdrCfg = config.nomos.herdr;
  themeCfg = config.nomos.theme;
  tomlFormat = pkgs.formats.toml { };
  light = themeCfg.palette.light;
  c = builtins.elemAt light.ansi;

  mitos = inputs.mitos.packages.${host.system}.mitos;

  # Mitos probes image support at startup via ratatui-image, which stops
  # reading at the DSR reply. herdr-core answers DSR before Herdr.app answers
  # the Kitty graphics query, so the late `ESC _Gi=31;OK ESC \` lands in the
  # editor as keystrokes. Detection already misses Kitty there, so skipping
  # the probe loses nothing; KONSOLE_VERSION is ratatui-image's only switch
  # that drops the Kitty/Sixel queries. HC_TERMINAL_SOCKET marks Herdr panes.
  mitosHerdr = pkgs.symlinkJoin {
    name = "mitos-herdr-${mitos.version}";
    paths = [ mitos ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/ms \
        --run 'if [ -n "''${HC_TERMINAL_SOCKET-}" ]; then export KONSOLE_VERSION=herdr; fi'
    '';
    inherit (mitos) meta;
  };

  mitosConfig = tomlFormat.generate "mitos-config.toml" {
    theme = {
      dark = "nord";
      light = "nord-light";
    };
  };

  nordLightTheme = ''
    # Nord Light (Snow Storm + Polar Night + contrast-tuned Frost & Aurora).
    # Inherits all syntax, LSP, diagnostic, and UI scopes from built-in `nord`.
    inherits = "nord"

    "ui.border" = "nord3"
    "ui.linenr" = "nord3_bright"
    "ui.virtual.inlay-hint" = { fg = "nord3_bright", modifiers = ["italic"] }
    "ui.statusline.normal" = { fg = "nord0", bg = "nord8" }
    "ui.statusline.select" = { fg = "nord0", bg = "nord7" }

    [palette]
    nord0 = "${light.bg}"
    nord1 = "${light.surface}"
    nord2 = "${light.selection}"
    nord3 = "${light.border}"
    nord3_bright = "${light.dim}"
    nord4 = "${light.fg}"
    nord5 = "${c 0}"
    nord6 = "${light.fg}"
    nord7 = "${c 14}"
    nord8 = "${c 6}"
    nord9 = "${c 4}"
    nord10 = "${light.accent}"
    nord11 = "${c 1}"
    nord12 = "${c 11}"
    nord13 = "${c 3}"
    nord14 = "${c 2}"
    nord15 = "${c 5}"
  '';
in
{
  options.nomos.editor = {
    enable = lib.mkEnableOption "Mitos (ms) modal host editor";
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${host.user} = {
      home = {
        packages = [
          (if herdrCfg.enable && herdrCfg.desktop then mitosHerdr else mitos)
        ];

        sessionVariables = {
          EDITOR = "ms";
          VISUAL = "ms";
        };
      };

      xdg.configFile = lib.mkIf themeCfg.enable {
        "mitos/config.toml".source = mitosConfig;
        "mitos/themes/nord-light.toml".text = nordLightTheme;
      };
    };
  };
}
