# Placeholder hardware layout so nixosConfigurations.amarna evaluates cleanly
# before bare-metal installation. On amarna, overwrite this file before
# running ./bootstrap:
#   nixos-generate-config --show-hardware-config > hosts/amarna/hardware-configuration.nix
{ lib, ... }:
{
  fileSystems."/" = lib.mkDefault {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };
}
