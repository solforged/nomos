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
    enable = lib.mkEnableOption "core cross-platform CLI utilities, moor pager, and Python/uv scratch runtime";
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${host.user} = {
      home = {
        # python3 and uv are a scratch runtime for one-off scripts (uv run
        # --with); project toolchains belong in each project's devShell.
        packages = [
          pkgs.moor
          pkgs.python3
          pkgs.uv
        ];

        sessionVariables = {
          PAGER = "moor";
          MANPAGER = "moor";
        };
      };

      programs = {
        bat.enable = true;

        btop = {
          enable = true;
          package =
            if host.platform == "nixos" && config.nomos.nixos.nvidia.enable then pkgs.btop-cuda else pkgs.btop;
        };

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
