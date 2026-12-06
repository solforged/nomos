# Placeholder hardware layout so nixosConfigurations.amarna evaluates cleanly
# before bare-metal installation. On amarna, overwrite this file before
# running ./bootstrap:
#   nixos-generate-config --show-hardware-config > hosts/amarna/hardware-configuration.nix
{ lib, ... }:
{
  boot.loader = {
    systemd-boot.enable = lib.mkDefault true;
    efi.canTouchEfiVariables = lib.mkDefault true;
  };

  fileSystems."/" = lib.mkDefault {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };
}
