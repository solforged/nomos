{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.terminalBrowser;
  agentsCfg = config.nomos.agents;
  herdrCfg = config.nomos.herdr;
  isDarwin = host.platform == "darwin";
  herdrBridge = isDarwin && herdrCfg.enable && herdrCfg.desktop;

  bridgePath = lib.concatStringsSep ":" [
    "/opt/homebrew/bin"
    "/etc/profiles/per-user/${host.user}/bin"
    "/run/current-system/sw/bin"
    "/usr/bin"
    "/bin"
  ];
in
{
  options.nomos.terminalBrowser = {
    enable = lib.mkEnableOption "terminal-browser, agent skill, and Herdr.app terminal-socket bridge";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        nomos.agents.skills.terminal-browser = ./skill;

        home-manager.users.${host.user} =
          { config, lib, ... }:
          let
            bridgeSocket = "${config.xdg.stateHome}/herdr-app/terminal-browser.sock";
            bridgeCacheDir = "${config.xdg.cacheHome}/terminal-browser";
          in
          {
            home = {
              sessionVariables = {
                TERMINAL_BROWSER_NO_TELEMETRY = "1";
              }
              // lib.optionalAttrs herdrBridge {
                # herdr-core answers DA1 before Herdr.app replies to Kitty graphics
                # queries (a=q), causing probeGraphics() to false-negative even though
                # Herdr.app renders Kitty graphics and Unicode placeholders natively.
                PIXEL_SKIP_GRAPHICS_CHECK = "1";
                TERMINAL_BROWSER_TERMINAL_SOCKET = bridgeSocket;
              };

              activation.terminalBrowserDirs = lib.mkIf herdrBridge (
                lib.hm.dag.entryBefore [ "setupLaunchAgents" ] ''
                  run mkdir -p ${lib.escapeShellArg "${config.xdg.stateHome}/herdr-app"} ${lib.escapeShellArg bridgeCacheDir}
                ''
              );
            };

            xdg.stateFile."terminal-browser/skills-choice" = {
              force = true;
              text = "no\n";
            };

            programs.claude-code = lib.mkIf agentsCfg.claudeCode.enable {
              mutableSettings = true;
              settings.sandbox.excludedCommands = [ "terminal-browser" ];
            };

            launchd.agents.terminal-browser-herdr-bridge = lib.mkIf herdrBridge {
              enable = true;
              domain = "gui";
              config = {
                ProgramArguments = [
                  (lib.getExe pkgs.nodejs)
                  "${./herdr-bridge.mjs}"
                  bridgeSocket
                ];
                EnvironmentVariables = {
                  PATH = bridgePath;
                  XDG_CONFIG_HOME = config.xdg.configHome;
                  XDG_STATE_HOME = config.xdg.stateHome;
                };
                RunAtLoad = true;
                KeepAlive = true;
                ThrottleInterval = 2;
                ProcessType = "Background";
                StandardOutPath = "${bridgeCacheDir}/herdr-bridge.log";
                StandardErrorPath = "${bridgeCacheDir}/herdr-bridge.log";
              };
            };
          };
      }
      (lib.optionalAttrs isDarwin {
        nomos.darwin.homebrew.casks = [ "terminal-browser" ];
      })
    ]
  );
}
