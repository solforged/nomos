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
    boot.loader = {
      systemd-boot = {
        enable = lib.mkDefault true;
        configurationLimit = lib.mkDefault 10;
        # The editor allows init=/bin/sh at the console, a root shell
        # with no password.
        editor = false;
      };
      efi.canTouchEfiVariables = lib.mkDefault true;
    };

    zramSwap.enable = lib.mkDefault true;

    nix = {
      settings = {
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        auto-optimise-store = true;
        use-xdg-base-directories = true;
        # Not @wheel: a trusted user is root-equivalent through the daemon,
        # which would let anything running as the user skip sudo's password.
        trusted-users = [ "root" ];
      };
      gc = {
        automatic = lib.mkDefault (!config.nomos.nh.enable);
        dates = lib.mkDefault "weekly";
        options = lib.mkDefault "--delete-older-than 14d";
      };
    };

    networking = {
      hostName = host.name;
      networkmanager.enable = lib.mkDefault true;
      nftables.enable = lib.mkDefault true;
      firewall = {
        enable = true;
        trustedInterfaces = lib.optional (config.nomos.tailscale.mode == "daemon") "tailscale0";
      };
    };

    time.timeZone = lib.mkDefault "America/Los_Angeles";
    i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

    services.openssh = {
      enable = true;
      # tailscale0 is a trusted interface in daemon mode, so sshd stays
      # reachable over the tailnet; keep port 22 open elsewhere only when
      # there is no tailnet path in.
      openFirewall = lib.mkDefault (config.nomos.tailscale.mode != "daemon");
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    security.sudo.wheelNeedsPassword = lib.mkDefault true;

    # Firmware updates (UEFI, NVMe, peripherals) via LVFS: `fwupdmgr refresh
    # && fwupdmgr get-updates`, then `fwupdmgr update`.
    services.fwupd.enable = lib.mkDefault true;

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
