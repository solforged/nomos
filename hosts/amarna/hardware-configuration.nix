# Placeholder hardware scan so nixosConfigurations.amarna evaluates cleanly
# before bare-metal installation. Disk layout and filesystems live in
# disko.nix; on amarna, overwrite this file with:
#   nixos-generate-config --no-filesystems --show-hardware-config > hosts/amarna/hardware-configuration.nix
{ }
