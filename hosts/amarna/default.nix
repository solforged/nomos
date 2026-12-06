{ lib, pkgs, ... }:
{
  imports = [
    ./disko.nix
    ./hardware-configuration.nix
  ];

  # Linux 7.2+ carries mainline MediaTek MT7927 Wi-Fi 7 (ProArt X870E) and
  # Zen 5 (Ryzen 9 9950X) improvements; works with NVIDIA open driver for
  # RTX PRO 6000 Blackwell.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  hardware = {
    cpu.amd.updateMicrocode = lib.mkDefault true;
    enableRedistributableFirmware = lib.mkDefault true;
  };

  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [ "/" ];
  };

  nomos = {
    role = "server";

    containers.enable = true;
    editor.enable = true;
    nixos.nvidia.enable = true;
    tailscale.ssh = true;
  };
}
