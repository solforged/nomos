{
  config,
  host,
  lib,
  ...
}:
let
  cfg = config.nomos.tailscale;
  isDarwin = host.platform == "darwin";
  isNixos = host.platform == "nixos";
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

    ssh = lib.mkEnableOption "Tailscale SSH server support on NixOS (passes --ssh via extraSetFlags)";
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = cfg.mode != "app" || isDarwin;
          message = "nomos.tailscale.mode = \"app\" is only supported on macOS (use \"daemon\" on NixOS).";
        }
        {
          assertion = !cfg.ssh || (isNixos && cfg.mode == "daemon");
          message = "nomos.tailscale.ssh requires NixOS with nomos.tailscale.mode = \"daemon\".";
        }
      ];
    }
    (lib.mkIf (cfg.mode == "daemon") {
      services.tailscale = {
        enable = true;
      }
      // lib.optionalAttrs isNixos {
        openFirewall = true;
        extraSetFlags = lib.optional cfg.ssh "--ssh";
      };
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
