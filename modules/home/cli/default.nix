{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.cli;
in
{
  options.nomos.cli = {
    enable = lib.mkEnableOption "core cross-platform CLI utilities and moor pager";
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${host.user} = {
      home = {
        packages = [
          pkgs.age
          pkgs.moor
          pkgs.sops
        ];

        sessionVariables = {
          PAGER = "moor";
          MANPAGER = "moor";
        };
      };

      programs = {
        bat.enable = true;

        eza = {
          enable = true;
          enableZshIntegration = true;
          git = true;
          icons = "auto";
        };

        fd.enable = true;

        gh = {
          enable = true;
          gitCredentialHelper.enable = false;
          settings.git_protocol = "ssh";
        };

        jq.enable = true;
        ripgrep.enable = true;

        zsh.shellAliases.cat = "bat";
      };
    };
  };
}
