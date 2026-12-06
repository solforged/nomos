{
  config,
  host,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.nixos;
in
{
  options.nomos.nixos = {
    authorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "SSH public keys authorized to log into the primary user on this NixOS host.";
    };
  };

  config = {
    nix = {
      settings = {
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        auto-optimise-store = true;
        trusted-users = [
          "root"
          "@wheel"
        ];
      };
      gc = {
        automatic = true;
        dates = "weekly";
        options = "--delete-older-than 14d";
      };
    };

    networking = {
      hostName = host.name;
      networkmanager.enable = lib.mkDefault true;
      firewall = {
        enable = true;
        trustedInterfaces = lib.optional (config.nomos.tailscale.mode == "daemon") "tailscale0";
      };
    };

    time.timeZone = lib.mkDefault "America/Los_Angeles";
    i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

    services.openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    security.sudo.wheelNeedsPassword = lib.mkDefault true;

    users.users.${host.user} = {
      isNormalUser = true;
      shell = lib.mkIf config.nomos.shell.enable pkgs.zsh;
      extraGroups = [
        "wheel"
        "networkmanager"
      ];
      autoSubUidGidRange = true;
      openssh.authorizedKeys.keys = cfg.authorizedKeys;
    };

    environment.systemPackages = [
      pkgs.curl
      pkgs.git
      pkgs.vim
    ];

    system = {
      stateVersion = host.nixosStateVersion;
      configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
    };
  };
}
