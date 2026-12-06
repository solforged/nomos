{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.containers;
  devboxPkg = pkgs.runCommand "devbox" { } ''
    mkdir -p "$out/bin"
    sed "s|@baseDir@|${../../../containers/dev-base}|g" ${./devbox} > "$out/bin/devbox"
    chmod +x "$out/bin/devbox"
  '';
in
{
  config = lib.mkIf cfg.enable {
    home-manager.users.${host.user}.home.packages = [ devboxPkg ];
  };
}
