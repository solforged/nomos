{
  config,
  host,
  inputs,
  lib,
  ...
}:
let
  cfg = config.nomos.editor;
in
{
  options.nomos.editor = {
    enable = lib.mkEnableOption "Mitos (ms) modal host editor";
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${host.user}.home = {
      packages = [
        inputs.mitos.packages.${host.system}.mitos
      ];

      sessionVariables = {
        EDITOR = "ms";
        VISUAL = "ms";
      };
    };
  };
}
