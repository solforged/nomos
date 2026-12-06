{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.ssh;
  isDarwin = host.platform == "darwin";
  askpassPkg = pkgs.runCommand "ssh-askpass-keychain" { } ''
    install -Dm755 ${./ssh-askpass-keychain} "$out/bin/ssh-askpass-keychain"
  '';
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

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        home-manager.users.${host.user} = {
          home = {
            packages = [ pkgs.openssh ] ++ lib.optional cfg.yubikey pkgs.yubikey-manager;

            sessionVariables =
              if isDarwin then
                {
                  SSH_ASKPASS = "${askpassPkg}/bin/ssh-askpass-keychain";
                  SSH_ASKPASS_REQUIRE = "force";
                }
              # A graphical prompt for key passphrases and YubiKey PINs when
              # there's no terminal (`!` commands, agents, git-sign); with
              # one, ssh still prompts in the terminal. GTK4, Wayland-native.
              else
                lib.optionalAttrs config.nomos.nixos.workstation.enable {
                  SSH_ASKPASS = "${pkgs.gcr_4}/libexec/gcr4-ssh-askpass";
                };
          };

          services.ssh-agent.enable = true;

          programs.ssh = {
            enable = true;
            enableDefaultConfig = false;

            settings = {
              "*" = {
                AddKeysToAgent = "yes";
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
      }
      (lib.optionalAttrs (host.platform == "nixos") {
        services.pcscd.enable = lib.mkIf cfg.yubikey true;
      })
    ]
  );
}
