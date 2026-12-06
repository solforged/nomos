{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.agents;
in
{
  options.nomos.agents = {
    antigravity.enable = lib.mkEnableOption "Antigravity CLI (agy) and Node.js hook runtime";
  };

  config = lib.mkIf cfg.antigravity.enable {
    nomos.allowUnfreePackages = [ "antigravity-cli" ];

    home-manager.users.${host.user}.home.packages = [
      pkgs.antigravity-cli
      pkgs.nodejs
    ];
  };
}
