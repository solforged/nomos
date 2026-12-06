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

    secureBoot.enable = lib.mkEnableOption ''
      Secure Boot through Lanzaboote. Keys are generated on first boot and,
      with the firmware in setup mode, enrolled on the next; see
      docs/secure-boot.md'';

    u2fKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "<KeyHandle>,<UserKey>,es256,+presence" ];
      description = ''
        FIDO2 registrations, from `pamu2fcfg -n -o pam://nomos -i pam://nomos`
        without the leading colon. When set, a touch on one of these keys
        replaces the password for sudo and polkit prompts.
      '';
    };
  };

  config = {
    boot.loader = {
      systemd-boot = {
        # Lanzaboote installs its own signed systemd-boot.
        enable = lib.mkDefault (!cfg.secureBoot.enable);
        configurationLimit = lib.mkDefault 10;
        # The editor allows init=/bin/sh at the console, a root shell
        # with no password.
        editor = false;
      };
      efi.canTouchEfiVariables = lib.mkDefault true;
    };

    # Inherits configurationLimit and editor = false from systemd-boot above.
    boot.lanzaboote = lib.mkIf cfg.secureBoot.enable {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
      autoGenerateKeys.enable = true;
      # Microsoft's keys are included by default; NVIDIA option ROMs need them.
      autoEnrollKeys = {
        enable = true;
        autoReboot = true;
      };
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
        # Service users never need the daemon; keeps its socket out of reach
        # of a compromised one.
        allowed-users = [ "@wheel" ];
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
        # Only SSH, not every port, so a compromised tailnet device can't
        # reach dev servers or game ports listening on all interfaces.
        interfaces.tailscale0.allowedTCPPorts = lib.mkIf (config.nomos.tailscale.mode == "daemon") [ 22 ];
      };
    };

    time.timeZone = lib.mkDefault "America/Los_Angeles";
    i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

    services.openssh = {
      enable = true;
      # In daemon mode the firewall opens port 22 on tailscale0, so sshd
      # stays reachable over the tailnet; keep it open elsewhere only when
      # there is no tailnet path in.
      openFirewall = lib.mkDefault (config.nomos.tailscale.mode != "daemon");
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    # Memory-safe sudo (Ubuntu's default since 25.10), executable by wheel only.
    security.sudo-rs = {
      enable = true;
      execWheelOnly = true;
      wheelNeedsPassword = lib.mkDefault true;
      # With a key, authorizing is a touch, so don't cache it: code running
      # as the user can't ride a recent sudo in the same terminal.
      extraConfig = lib.mkIf (cfg.u2fKeys != [ ]) "Defaults timestamp_timeout=0\n";
    };

    # Touch-to-authorize for privilege escalation only. Logins keep the
    # password, which also unlocks the keyring; over SSH, with no key
    # attached, sudo falls through to the password.
    security.pam = lib.mkIf (cfg.u2fKeys != [ ]) {
      u2f.settings = {
        # Host-independent, so one registration per key covers the fleet.
        origin = "pam://nomos";
        appid = "pam://nomos";
        # In the store: root-owned and immutable, so nothing running as the
        # user can register another key.
        authfile = pkgs.writeText "u2f-mappings" (
          lib.concatStringsSep ":" ([ host.user ] ++ cfg.u2fKeys) + "\n"
        );
        cue = true;
      };
      services = {
        sudo.u2f.enable = true;
        # sudo-rs authenticates `sudo -i` under its own service.
        sudo-i.u2f.enable = true;
        polkit-1.u2f.enable = true;
      };
    };

    # Firmware updates (UEFI, NVMe, peripherals) via LVFS: `fwupdmgr refresh
    # && fwupdmgr get-updates`, then `fwupdmgr update`.
    services.fwupd.enable = lib.mkDefault true;

    # Creates users and groups from a systemd unit instead of the Perl
    # activation script; it keeps existing entries while users stay mutable.
    services.userborn.enable = true;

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
    ]
    ++ lib.optional cfg.secureBoot.enable pkgs.sbctl;

    system = {
      stateVersion = host.nixosStateVersion;
      configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
    };
  };
}
