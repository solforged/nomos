{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.fonts;
  isNixos = host.platform == "nixos";
in
{
  options.nomos.fonts = {
    enable = lib.mkEnableOption "cross-platform workstation fonts";
  };

  # mkMerge, not `//`: a shallow update would let the NixOS-only `fonts`
  # set replace the shared one and drop fonts.packages.
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        fonts.packages =
          config.nomos.theme.font.mono.packages
          ++ lib.optionals isNixos [
            pkgs.ibm-plex.sans
            pkgs.ibm-plex.serif
            pkgs.noto-fonts-color-emoji
          ];
      }
      # nix-darwin has no fonts.fontconfig, so this stays an attrset guard.
      (lib.optionalAttrs isNixos {
        fonts.fontconfig.defaultFonts = {
          monospace = [
            config.nomos.theme.font.mono.name
            "Symbols Nerd Font"
          ];
          sansSerif = [ "IBM Plex Sans" ];
          serif = [ "IBM Plex Serif" ];
          emoji = [ "Noto Color Emoji" ];
        };
      })
    ]
  );
}
