# `nix run .#provision`: reinstall a NixOS host with LUKS2, Secure Boot and
# TPM2 unlock. See docs/secure-boot.md.
{
  pkgs,
  self,
  disko,
}:
pkgs.writeShellApplication {
  name = "provision";
  runtimeInputs = [
    disko
    pkgs.coreutils
    pkgs.gnutar
    pkgs.jq
    pkgs.nvme-cli
    pkgs.sbctl
    pkgs.util-linux
    pkgs.zstd
  ];
  text = ''
    FLAKE=${self}
  ''
  + builtins.readFile ./provision.sh;
}
