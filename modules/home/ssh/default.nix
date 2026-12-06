{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.ssh;
in
{
  options.nomos.ssh = {
    enable = lib.mkEnableOption "OpenSSH client configuration and tooling";

    yubikey = lib.mkEnableOption "YubiKey CLI tooling (ykman)";

    githubIdentityFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "SSH private key path used to authenticate to github.com.";
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${host.user} = {
      home.packages = [ pkgs.openssh ] ++ lib.optional cfg.yubikey pkgs.yubikey-manager;

      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;

        settings = {
          "*" = {
            AddKeysToAgent = "no";
            ForwardAgent = "no";
            IdentitiesOnly = "yes";
            HashKnownHosts = "no";
            ServerAliveInterval = 60;
            ServerAliveCountMax = 3;
            ControlMaster = "auto";
            ControlPersist = "10m";
            ControlPath = "~/.ssh/cm-%C";
          };
        }
        // lib.optionalAttrs (cfg.githubIdentityFile != null) {
          "github.com" = {
            HostName = "github.com";
            User = "git";
            IdentityFile = cfg.githubIdentityFile;
          };
        };
      };
    };
  };
}
