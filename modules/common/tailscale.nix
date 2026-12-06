{
  config,
  host,
  lib,
  ...
}:
let
  cfg = config.nomos.tailscale;
  isDarwin = host.platform == "darwin";
in
{
  options.nomos.tailscale = {
    mode = lib.mkOption {
      type = lib.types.enum [
        "off"
        "daemon"
        "app"
      ];
      default = "off";
      description = ''
        Tailscale installation mode:
        - "off": do not manage Tailscale
        - "daemon": system tailscaled service (services.tailscale on macOS and NixOS)
        - "app": macOS Tailscale menu bar app via Homebrew cask (tailscale-app)
      '';
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = cfg.mode != "app" || isDarwin;
          message = "nomos.tailscale.mode = \"app\" is only supported on macOS (use \"daemon\" on NixOS).";
        }
      ];
    }
    (lib.mkIf (cfg.mode == "daemon") {
      services.tailscale.enable = true;
    })
    (lib.optionalAttrs isDarwin (
      lib.mkIf (cfg.mode == "app") {
        assertions = [
          {
            assertion = config.nomos.darwin.homebrew.enable;
            message = "nomos.tailscale.mode = \"app\" requires nomos.darwin.homebrew.enable = true.";
          }
        ];

        nomos.darwin.homebrew.casks = [ "tailscale-app" ];
      }
    ))
  ];
}
