{
  host,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./disko.nix
    ./hardware-configuration.nix
  ];

  # Linux 7.2+ carries mainline MediaTek MT7927 Wi-Fi 7 (ProArt X870E) and
  # Zen 5 (Ryzen 9 9950X) improvements; works with NVIDIA open driver for
  # RTX PRO 6000 Blackwell.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # The boot menu and the disk unlock prompt draw through the GPU's UEFI
  # driver (GOP), not NVIDIA's Linux one. "max" asks it for its highest
  # mode, which the kernel's simpledrm console inherits until nvidia-drm
  # takes over at 4K. The GOP tops out at 1920x1080, so leave the console
  # font to the kernel: it picks 8x16 there and 16x32 at 4K, where a fixed
  # 16x32 font would double in size on the unlock prompt.
  # Lanzaboote reads consoleMode from systemd-boot's option.
  boot.loader.systemd-boot.consoleMode = "max";

  hardware = {
    cpu.amd.updateMicrocode = lib.mkDefault true;
    enableRedistributableFirmware = lib.mkDefault true;
  };

  # Phone pairing on the LAN. Opens 1714-1764 TCP/UDP on every interface;
  # UWSM's XDG autostart launches kdeconnectd with the Hyprland session.
  programs.kdeconnect.enable = true;

  services = {
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = [ "/" ];
    };

    # WebHID access for Keychron Q6 Max (3434:*) so Keychron Launcher / VIA work
    # in Brave without opening other hidraw devices (such as YubiKeys), and
    # clears the bogus joystick tag that breaks Steam controller indexing.
    udev.packages = [ pkgs.keychron-udev-rules ];
  };

  nomos = {
    role = "workstation";

    agents.pi.enable = true;

    nixos = {
      # Herdr mobile app, added to the fleet YubiKey keys.
      authorizedKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMVrCjLXeuTgLhOM0L/k2LeFEIMtdmh7WL07lSaRQU6U herdr-mobile"
      ];
      gaming.enable = true;
      media.enable = true;
      nvidia.enable = true;
      secureBoot.enable = true;
      # 32" 4K panel: 1.25 gives a 3072x1728 logical desktop.
      workstation.monitorScale = 1.25;
    };
    tailscale.ssh = true;
  };

  # 10 pt fits the 32" 4K panel at 1.25 scale better than the fleet's 12;
  # only Ghostty shrinks, the rest of the desktop keeps nomos.theme's size.
  home-manager.users.${host.user}.programs.ghostty.settings.font-size = 10;
}
