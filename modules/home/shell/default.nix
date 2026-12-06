{
  config,
  host,
  lib,
  ...
}:
let
  cfg = config.nomos.shell;
  themeCfg = config.nomos.theme;
in
{
  options.nomos.shell = {
    enable = lib.mkEnableOption "platform-neutral Zsh shell environment";
  };

  config = lib.mkIf cfg.enable {
    programs.zsh = {
      enable = true;
      enableGlobalCompInit = false;
      promptInit = "";
    };

    home-manager.users.${host.user} =
      { config, lib, ... }:
      let
        homeDir = config.home.homeDirectory;
      in
      {
        home.sessionVariables = {
          EDITOR = lib.mkDefault "vi";
          VISUAL = lib.mkDefault "vi";
          PAGER = lib.mkDefault "less";
          ATUIN_CONFIG_DIR = "${config.xdg.configHome}/atuin";
          ATUIN_HOME = "${config.xdg.dataHome}/atuin";
        };

        programs = {
          zsh = {
            enable = true;
            dotDir = "${config.xdg.configHome}/zsh";
            cdpath = [ "${homeDir}/src" ];
            dirHashes = {
              src = "${homeDir}/src";
              dl = "${homeDir}/Downloads";
              doc = "${homeDir}/Documents";
              cfg = config.xdg.configHome;
            }
            // lib.optionalAttrs (host.platform == "darwin") {
              as = "${homeDir}/Library/Application Support";
              lib = "${homeDir}/Library";
            };
            enableCompletion = true;
            completionInit = ''
              mkdir -p "${config.xdg.cacheHome}/zsh"
              zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
              zstyle ':completion:*' use-cache on
              zstyle ':completion:*' cache-path "${config.xdg.cacheHome}/zsh/zcompcache"
              zstyle ':completion:*' menu select
              zstyle ':completion:*' group-name ""
              zstyle ':completion:*:descriptions' format '%F{yellow}-- %d --%f'
              autoload -Uz compinit
              compinit -i -d "${config.xdg.cacheHome}/zsh/zcompdump"
            '';

            history = {
              path = "${config.xdg.stateHome}/zsh/history";
              size = 120000;
              save = 100000;
              append = true;
              share = false;
              ignoreAllDups = true;
              expireDuplicatesFirst = true;
              ignoreSpace = true;
              extended = true;
            };

            initContent = lib.mkMerge [
              (lib.mkOrder 550 ''
                setopt AUTO_CD AUTO_PUSHD PUSHD_IGNORE_DUPS PUSHD_SILENT
                setopt INTERACTIVE_COMMENTS HIST_REDUCE_BLANKS HIST_VERIFY

                # Emacs keys even when EDITOR names vi; ^W and Alt-Backspace stop at / and =.
                bindkey -e
                WORDCHARS=''${WORDCHARS//[\/=]/}

                # Up and Down search history for lines starting with what is typed.
                autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
                zle -N up-line-or-beginning-search
                zle -N down-line-or-beginning-search
                bindkey '^[[A' up-line-or-beginning-search '^[OA' up-line-or-beginning-search
                bindkey '^[[B' down-line-or-beginning-search '^[OB' down-line-or-beginning-search

                # Alt-E / ^X^E edits the command line in $EDITOR; Alt-H opens run-help.
                autoload -Uz edit-command-line
                zle -N edit-command-line
                bindkey '^X^E' edit-command-line '^[e' edit-command-line
                alias run-help >/dev/null && unalias run-help
                autoload -Uz run-help

                source ${./abbr.zsh}
                abbr g=git gg=lazygit gs='git status -sb' gd='git diff' gl='git log --oneline --graph'
                abbr gb='git branch' gw='git switch' ga='git add' gf='git fetch'
                abbr mk='mkdir -p' sz='du -sh'
                abbr e='ms'
                abbr cdn='cd ~/src/nomos'
                abbr --set-cursor gm='git commit -m "%"'
              '')

              ''
                source ${./prompt.zsh}
              ''

              # Load custom Fish-style suggestions and syntax highlighting last so
              # accept widgets wrap everything registered above (fzf, atuin, abbr).
              (lib.mkAfter ''
                source ${./autosuggest.zsh}
                source ${./highlighting.zsh}
              '')
            ];
          };

          direnv = {
            enable = true;
            nix-direnv.enable = true;
            enableZshIntegration = true;
            silent = true;
          };

          fzf = {
            enable = true;
            enableZshIntegration = true;
            # Let atuin own Ctrl-R history search; keep fzf on Ctrl-T and Alt-C.
            historyWidget.command = "";
            defaultOptions = lib.mkIf themeCfg.enable [ "--color=16" ];
            colors = lib.mkIf themeCfg.enable {
              bg = "-1";
              "bg+" = "-1";
              border = "8";
              fg = "-1";
              "fg+" = "-1:bold";
              gutter = "-1";
              header = "4";
              hl = "4";
              "hl+" = "6:bold";
              info = "8";
              marker = "2";
              pointer = "6";
              prompt = "4";
              spinner = "6";
            };
          };

          zoxide = {
            enable = true;
            enableZshIntegration = true;
          };

          atuin = {
            enable = true;
            enableZshIntegration = true;
            flags = [ "--disable-up-arrow" ];
            settings = {
              style = "compact";
              inline_height = 20;
              search_mode = "fuzzy";
            };
          };
        };
      };
  };
}
