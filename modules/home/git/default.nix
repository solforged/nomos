{
  config,
  host,
  lib,
  ...
}:
let
  cfg = config.nomos.git;
in
{
  options.nomos.git = {
    enable = lib.mkEnableOption "Git, Delta, Lazygit, and Jujutsu VCS configuration";

    userName = lib.mkOption {
      type = lib.types.str;
      description = "Default commit author name.";
    };

    userEmail = lib.mkOption {
      type = lib.types.str;
      description = "Default commit author email.";
    };

    requireSignedPush = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Block unsigned pushes in Git and sign on push in Jujutsu.";
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${host.user} = {
      programs = {
        git = {
          enable = true;

          settings = {
            user = {
              name = cfg.userName;
              email = cfg.userEmail;
            };

            init.defaultBranch = "main";
            pull.rebase = true;
            rebase = {
              autoStash = true;
              autoSquash = true;
              updateRefs = true;
            };
            fetch = {
              prune = true;
              pruneTags = true;
            };
            push.autoSetupRemote = true;
            merge.conflictStyle = "zdiff3";
            diff = {
              algorithm = "histogram";
              colorMoved = "default";
              renames = true;
            };
            rerere = {
              enabled = true;
              autoUpdate = true;
            };
            commit = {
              verbose = true;
              gpgsign = lib.mkDefault false;
            };
            tag = {
              gpgsign = lib.mkDefault false;
              sort = "version:refname";
            };
            branch.sort = "-committerdate";
            gpg.format = "ssh";
          };

          ignores = [
            ".DS_Store"
            "._*"
            ".direnv/"
            "result"
            "result-*"
          ];

          hooks = lib.mkIf cfg.requireSignedPush {
            pre-push = ./pre-push;
          };
        };

        delta = {
          enable = true;
          enableGitIntegration = true;
          enableJujutsuIntegration = true;
          options = {
            navigate = true;
            line-numbers = true;
          };
        };

        lazygit = {
          enable = true;
          enableZshIntegration = false;
          settings = {
            git.pagers = [
              {
                colorArg = "always";
                pager = "delta --paging=never";
              }
            ];
          };
        };

        jujutsu = {
          enable = true;
          settings = {
            user = {
              name = cfg.userName;
              email = cfg.userEmail;
            };
            ui.default-command = "log";
            signing = {
              behavior = "drop";
              backend = "ssh";
            };
            git.sign-on-push = cfg.requireSignedPush;
          };
        };
      };
    };
  };
}
