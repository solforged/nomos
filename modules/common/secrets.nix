{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.secrets;
in
{
  options.nomos.secrets = {
    enable = lib.mkEnableOption "sops-nix pure-age secrets and admin tooling";

    yubikeyAdmin = lib.mkOption {
      type = lib.types.bool;
      default = config.nomos.ssh.yubikey;
      description = "Install age-plugin-yubikey and configure SOPS_AGE_KEY_FILE for YubiKey admin editing.";
    };

    defaultSopsFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Optional default encrypted SOPS file for this host.";
    };
  };

  config = lib.mkMerge [
    {
      # Keep sops-nix strictly pure-age across all hosts (never pull in GnuPG).
      sops.gnupg.sshKeyPaths = [ ];
    }
    (lib.mkIf cfg.enable {
      sops = {
        defaultSopsFile = lib.mkIf (cfg.defaultSopsFile != null) cfg.defaultSopsFile;
        age = {
          keyFile = "/var/lib/sops-nix/key.txt";
          generateKey = true;
          sshKeyPaths = [ ];
        };
      };

      home-manager.users.${host.user} =
        { config, ... }:
        {
          home = {
            packages = [
              pkgs.age
              pkgs.sops
            ]
            ++ lib.optional cfg.yubikeyAdmin pkgs.age-plugin-yubikey;

            sessionVariables = lib.mkIf cfg.yubikeyAdmin {
              SOPS_AGE_KEY_FILE = "${config.xdg.configHome}/sops/age/keys.txt";
            };
          };
        };
    })
  ];
}
