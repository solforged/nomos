{
  imports = [ ./hardware-configuration.nix ];

  nomos = {
    role = "server";

    containers.enable = true;
    editor.enable = true;
    nixos.nvidia.enable = true;
    tailscale.ssh = true;
  };
}
