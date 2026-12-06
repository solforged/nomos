{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.git;
  themeCfg = config.nomos.theme;
  sshKeygen = lib.getExe' pkgs.openssh "ssh-keygen";
  sshAgent = lib.getExe' pkgs.openssh "ssh-agent";
  sshAdd = lib.getExe' pkgs.openssh "ssh-add";
  gitleaks = lib.getExe pkgs.gitleaks;
  gitSignPkg = pkgs.runCommand "git-sign" { } ''
    mkdir -p "$out/bin"
    sed \
      -e "s|@sshAgent@|${sshAgent}|g" \
      -e "s|@sshAdd@|${sshAdd}|g" \
      ${./git-sign} > "$out/bin/git-sign"
    chmod +x "$out/bin/git-sign"
  '';
  prePushHook = pkgs.runCommand "git-pre-push" { } ''
    sed "s|@gitleaks@|${gitleaks}|g" ${./pre-push} > "$out"
    chmod +x "$out"
  '';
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

    signingKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Path to the SSH public key used to sign commits (supports leading ~/ ).";
    };

    allowedSigners = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Authorized SSH signing public keys (e.g. primary and backup YubiKeys).";
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${host.user} =
      { config, ... }:
      let
        signingKeyPath =
          if cfg.signingKey == null then
            null
          else if lib.hasPrefix "~/" cfg.signingKey then
            "${config.home.homeDirectory}/${lib.removePrefix "~/" cfg.signingKey}"
          else
            cfg.signingKey;

        allowedSignersPath = "${config.xdg.configHome}/git/allowed_signers";
        hasAllowedSigners = cfg.allowedSigners != [ ];
      in
      {
        home.packages = [
          gitSignPkg
          pkgs.gitleaks
        ];

        xdg.configFile."git/allowed_signers" = lib.mkIf hasAllowedSigners {
          text = lib.concatMapStringsSep "\n" (key: "${cfg.userEmail} ${key}") cfg.allowedSigners + "\n";
        };

        programs = {
          git = {
            enable = true;

            settings = {
              user = {
                name = cfg.userName;
                email = cfg.userEmail;
              }
              // lib.optionalAttrs (signingKeyPath != null) {
                signingkey = signingKeyPath;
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
              # Sign outgoing commits, then push; arguments go to git push.
              alias.sp = "!git sign && git push";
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
              gpg = {
                format = "ssh";
                ssh = {
                  program = sshKeygen;
                }
                // lib.optionalAttrs hasAllowedSigners {
                  allowedSignersFile = allowedSignersPath;
                };
              };
            };

            ignores = [
              ".DS_Store"
              "._*"
              ".direnv/"
              "result"
              "result-*"
            ];

            hooks = lib.mkIf cfg.requireSignedPush {
              pre-push = prePushHook;
            };
          };

          delta = {
            enable = true;
            enableGitIntegration = true;
            enableJujutsuIntegration = true;
            options = {
              navigate = true;
              line-numbers = true;
            }
            // lib.optionalAttrs themeCfg.enable {
              # ANSI syntax follows the terminal's Nord Dark / Nord Light
              # palette while delta auto-detects dark/light diff backgrounds.
              syntax-theme = "ansi";
            };
          };

          lazygit = {
            enable = true;
            enableZshIntegration = false;
            settings = {
              git.diffRenderers = [
                {
                  colorArg = "always";
                  command = "delta --paging=never";
                }
              ];
            }
            // lib.optionalAttrs themeCfg.enable {
              gui.theme = {
                activeBorderColor = [
                  "cyan"
                  "bold"
                ];
                inactiveBorderColor = [ "default" ];
                searchingActiveBorderColor = [
                  "yellow"
                  "bold"
                ];
                optionsTextColor = [ "blue" ];
                unstagedChangesColor = [ "red" ];
                defaultFgColor = [ "default" ];
              };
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
                backends.ssh = {
                  program = sshKeygen;
                }
                // lib.optionalAttrs hasAllowedSigners {
                  allowed-signers = allowedSignersPath;
                };
              }
              // lib.optionalAttrs (signingKeyPath != null) {
                key = signingKeyPath;
              };
              revsets = lib.optionalAttrs cfg.requireSignedPush {
                git-sign-on-push = "~signed() & mine()";
              };
            };
          };
        };
      };
  };
}
