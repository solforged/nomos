{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.containers;
in
{
  options.nomos.containers = {
    enable = lib.mkEnableOption "container runtime (OrbStack on macOS, rootless Podman on NixOS)";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      (lib.optionalAttrs (host.platform == "darwin") {
        assertions = [
          {
            assertion = config.nomos.darwin.homebrew.enable;
            message = "nomos.containers on macOS requires nomos.darwin.homebrew.enable = true.";
          }
        ];

        nomos.darwin.homebrew.casks = [ "orbstack" ];
      })
      (lib.optionalAttrs (host.platform == "nixos") {
        virtualisation.podman = {
          enable = true;
          dockerCompat = true;
          dockerSocket.enable = true;
          defaultNetwork.settings.dns_enabled = true;
        };

        environment.systemPackages = [ pkgs.podman-compose ];
      })
    ]
  );
}
