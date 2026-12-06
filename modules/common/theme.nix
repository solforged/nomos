{
  lib,
  pkgs,
  ...
}:
let
  # Canonical Nord Dark (Polar Night, Snow Storm, Frost, Aurora) and a
  # contrast-tuned Nord Light variant on Snow Storm (#ECEFF4) that preserves
  # Nord hue angles while keeping ANSI and syntax colors legible in daylight.
  nordPalette = {
    dark = {
      bg = "#2E3440"; # nord0
      surface = "#3B4252"; # nord1
      selection = "#434C5E"; # nord2
      border = "#4C566A"; # nord3
      dim = "#616E88"; # nord3 brightened 10% for comments/hints
      fg = "#D8DEE9"; # nord4
      cursor = "#D8DEE9"; # nord4
      accent = "#88C0D0"; # nord8
      ansi = [
        "#3B4252" # 0  black   (nord1)
        "#BF616A" # 1  red     (nord11)
        "#A3BE8C" # 2  green   (nord14)
        "#EBCB8B" # 3  yellow  (nord13)
        "#81A1C1" # 4  blue    (nord9)
        "#B48EAD" # 5  magenta (nord15)
        "#88C0D0" # 6  cyan    (nord8)
        "#E5E9F0" # 7  white   (nord5)
        "#616E88" # 8  bright black (nord3+bright)
        "#BF616A" # 9  bright red
        "#A3BE8C" # 10 bright green
        "#EBCB8B" # 11 bright yellow
        "#81A1C1" # 12 bright blue
        "#B48EAD" # 13 bright magenta
        "#8FBCBB" # 14 bright cyan (nord7)
        "#ECEFF4" # 15 bright white (nord6)
      ];
    };

    light = {
      bg = "#ECEFF4"; # nord6
      surface = "#E5E9F0"; # nord5
      selection = "#D8DEE9"; # nord4
      border = "#C8D0DF";
      dim = "#6E7A91";
      fg = "#2E3440"; # nord0
      cursor = "#2E3440"; # nord0
      accent = "#5E81AC"; # nord10
      ansi = [
        "#3B4252" # 0  black   (nord1)
        "#A53844" # 1  red     (nord11 darkened)
        "#4A7336" # 2  green   (nord14 darkened)
        "#8A6518" # 3  yellow  (nord13 darkened)
        "#4B6A94" # 4  blue    (nord10 deepened)
        "#84587B" # 5  magenta (nord15 darkened)
        "#2E7382" # 6  cyan    (nord8 darkened)
        "#4C566A" # 7  white   (nord3)
        "#6E7A91" # 8  bright black (muted Polar Night)
        "#BF616A" # 9  bright red (nord11)
        "#5A8245" # 10 bright green
        "#A06848" # 11 bright yellow (nord12 darkened)
        "#5E81AC" # 12 bright blue (nord10)
        "#96688D" # 13 bright magenta
        "#3B7A7A" # 14 bright cyan (nord7 darkened)
        "#2E3440" # 15 bright white (nord0)
      ];
    };
  };
in
{
  options.nomos.theme = {
    enable = lib.mkEnableOption "fleet Nord (dark+light) color theme and monospace font baseline";

    font.mono = {
      name = lib.mkOption {
        type = lib.types.str;
        default = "IBM Plex Mono";
        description = "Primary monospace font family name.";
      };

      packages = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [
          pkgs.ibm-plex.mono
          pkgs.nerd-fonts.symbols-only
        ];
        description = "Font packages installed when nomos.fonts is enabled.";
      };

      size = lib.mkOption {
        type = lib.types.ints.positive;
        default = 12;
        description = "Default monospace font size in px/pt.";
      };

      ligatures = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether monospace font ligatures are enabled by default.";
      };
    };

    palette = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      default = nordPalette;
      description = "Dark and light color palettes shared across themed tool modules.";
    };
  };
}
