{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.herdr;
  themeCfg = config.nomos.theme;
  jsonFormat = pkgs.formats.json { };
  generatedSettings = jsonFormat.generate "herdr-app-settings.json" cfg.settings;
  mkHerdrTheme =
    name: p:
    jsonFormat.generate "herdr-theme-${name}.json" {
      background = p.bg;
      foreground = p.fg;
      inherit (p) selection cursor ansi;
      colors = {
        inherit (p) accent;
      };
    };
in
{
  options.nomos.herdr = {
    enable = lib.mkEnableOption "Herdr core runtime (hc) and optional desktop app";

    desktop = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install the Herdr desktop app (Homebrew cask on macOS, nixpkgs herdr-desktop on NixOS).";
    };

    settings = lib.mkOption {
      inherit (jsonFormat) type;
      default = { };
      description = ''
        Settings deep-merged into writable ~/.config/herdr-app/settings.json
        on activation, preserving GUI-managed keys.
      '';
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      (lib.mkIf (themeCfg.enable && cfg.desktop) {
        # Leave `appearance` unset so Herdr follows the system Dark/Light mode
        # and emits Mode 2031 / OSC 11 updates to running terminals.
        nomos.herdr.settings = {
          font = lib.mkDefault themeCfg.font.mono.name;
          font_size = lib.mkDefault themeCfg.font.mono.size;
          font_ligatures = lib.mkDefault themeCfg.font.mono.ligatures;
          theme = lib.mkDefault {
            dark = "nord-dark";
            light = "nord-light";
          };
        };
      })
      {
        home-manager.users.${host.user} =
          { config, lib, ... }:
          {
            xdg.configFile = lib.mkIf (themeCfg.enable && cfg.desktop) {
              "herdr-app/themes/nord-dark.json".source = mkHerdrTheme "nord-dark" themeCfg.palette.dark;
              "herdr-app/themes/nord-light.json".source = mkHerdrTheme "nord-light" themeCfg.palette.light;
            };

            home = {
              packages = [
                pkgs.herdr-core
              ]
              ++ lib.optional (cfg.desktop && host.platform != "darwin") pkgs.herdr-desktop;

              activation.herdrAppSettings = lib.mkIf (cfg.settings != { }) (
                lib.hm.dag.entryAfter [ "linkGeneration" ] (
                  lib.hm.generators.mkImpureConfigMerger {
                    inherit pkgs;
                    format = "json";
                    empty = "{}";
                    jqOperation = "$dynamic * $static";
                    path = "${config.xdg.configHome}/herdr-app/settings.json";
                    staticSettings = generatedSettings;
                    mode = "600";
                  }
                )
              );
            };
          };
      }
      (lib.optionalAttrs (host.platform == "darwin") {
        nomos.darwin.homebrew.casks = lib.mkIf cfg.desktop [ "herdr-app" ];
      })
    ]
  );
}
