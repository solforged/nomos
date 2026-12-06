{
  config,
  lib,
  ...
}:
let
  cfg = config.nomos.darwin.sudo;
in
{
  options.nomos.darwin.sudo = {
    enable = lib.mkEnableOption "biometric sudo authentication (Touch ID / Apple Watch)";

    touchId = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Allow Touch ID for sudo.";
    };

    watchId = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Allow Apple Watch for sudo.";
    };

    reattach = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Use pam_reattach so biometric sudo works inside terminal multiplexers.";
    };
  };

  config = lib.mkIf cfg.enable {
    security.pam.services.sudo_local = {
      touchIdAuth = cfg.touchId;
      watchIdAuth = cfg.watchId;
      inherit (cfg) reattach;
    };
  };
}
