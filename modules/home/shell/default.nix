{
  config,
  host,
  lib,
  ...
}:
let
  cfg = config.nomos.shell;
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
      { config, ... }:
      {
        xdg.enable = true;

        home.sessionVariables = {
          EDITOR = lib.mkDefault "vi";
          VISUAL = lib.mkDefault "vi";
          PAGER = lib.mkDefault "less";
        };

        programs = {
          zsh = {
            enable = true;
            dotDir = "${config.xdg.configHome}/zsh";
            enableCompletion = true;
            completionInit = ''
              mkdir -p "${config.xdg.cacheHome}/zsh"
              autoload -Uz compinit
              compinit -d "${config.xdg.cacheHome}/zsh/zcompdump"
            '';

            history = {
              path = "${config.xdg.stateHome}/zsh/history";
              size = 50000;
              save = 50000;
              append = true;
              share = false;
              ignoreAllDups = true;
              ignoreSpace = true;
              extended = true;
            };

            autosuggestion.enable = true;
            syntaxHighlighting.enable = true;
            initContent = ''
              source ${./prompt.zsh}
            '';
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
