{
  config,
  host,
  lib,
  ...
}:
let
  cfg = config.nomos.darwin.homebrew;
in
{
  options.nomos.darwin.homebrew = {
    enable = lib.mkEnableOption "declarative Homebrew via nix-homebrew for macOS GUI apps";

    casks = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Homebrew casks to install on this Mac.";
    };

    cleanup = lib.mkOption {
      type = lib.types.enum [
        "none"
        "check"
        "uninstall"
        "zap"
      ];
      default = "none";
      description = "Cleanup policy for unmanaged Homebrew packages on activation.";
    };
  };

  config = lib.mkIf cfg.enable {
    nix-homebrew = {
      enable = true;
      inherit (host) user;
      autoMigrate = true;
      mutableTaps = true;
    };

    homebrew = {
      enable = true;
      inherit (cfg) casks;
      onActivation = {
        inherit (cfg) cleanup;
        autoUpdate = false;
        upgrade = false;
      };
    };
  };
}
