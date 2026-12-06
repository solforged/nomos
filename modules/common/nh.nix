{
  config,
  host,
  lib,
  ...
}:
let
  cfg = config.nomos.nh;
  isNixos = host.platform == "nixos";
  homeDir = if host.platform == "darwin" then "/Users/${host.user}" else "/home/${host.user}";
in
{
  options.nomos.nh = {
    enable = lib.mkEnableOption "nh Nix CLI helper with NH_FLAKE defaults";

    flake = lib.mkOption {
      type = lib.types.str;
      default = "${homeDir}/src/nomos";
      description = "Default flake directory exported via NH_FLAKE.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.nh = {
      enable = true;
      inherit (cfg) flake;
    }
    // lib.optionalAttrs isNixos {
      clean = {
        enable = lib.mkDefault true;
        dates = lib.mkDefault "weekly";
        extraArgs = lib.mkDefault "--keep 5 --keep-since 14d";
      };
    };
  };
}
