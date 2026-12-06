{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.fonts;
in
{
  options.nomos.fonts = {
    enable = lib.mkEnableOption "cross-platform workstation fonts";
  };

  config = lib.mkIf cfg.enable {
    fonts.packages = [
      pkgs.ioskeley-mono.term-nf
    ];
  };
}
