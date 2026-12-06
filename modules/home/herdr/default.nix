{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.herdr;
  jsonFormat = pkgs.formats.json { };
  generatedSettings = jsonFormat.generate "herdr-app-settings.json" cfg.settings;
in
{
  options.nomos.herdr = {
    enable = lib.mkEnableOption "Herdr core runtime (hc) and optional macOS desktop app";

    desktop = lib.mkOption {
      type = lib.types.bool;
      default = host.platform == "darwin";
      description = "Install Herdr.app via Homebrew on macOS.";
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
      {
        home-manager.users.${host.user} =
          { config, lib, ... }:
          {
            home = {
              packages = [ pkgs.herdr-core ];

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
