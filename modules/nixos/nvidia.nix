{
  config,
  lib,
  ...
}:
let
  cfg = config.nomos.nixos.nvidia;
in
{
  options.nomos.nixos.nvidia = {
    enable = lib.mkEnableOption "NVIDIA proprietary/open kernel driver and CUDA container support";

    open = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Use NVIDIA open kernel modules (Turing / RTX 20xx and newer; set false for older GPUs).";
    };
  };

  config = lib.mkIf cfg.enable {
    nomos.allowUnfreePackages = [
      "nvidia-persistenced"
      "nvidia-settings"
      "nvidia-x11"
    ];

    services.xserver.videoDrivers = [ "nvidia" ];

    hardware = {
      graphics = {
        enable = true;
        enable32Bit = lib.mkDefault (config.nomos.role == "workstation");
      };

      nvidia = {
        modesetting.enable = true;
        inherit (cfg) open;
        nvidiaPersistenced = true;
      };

      nvidia-container-toolkit.enable = lib.mkIf config.nomos.containers.enable true;
    };
  };
}
