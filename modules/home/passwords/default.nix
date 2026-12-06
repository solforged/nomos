{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.passwords;
  agentsCfg = config.nomos.agents;
  isDarwin = host.platform == "darwin";
in
{
  options.nomos.passwords = {
    enable = lib.mkEnableOption "Proton Pass CLI and optional desktop app";

    desktop = lib.mkOption {
      type = lib.types.bool;
      default = isDarwin;
      description = "Install the Proton Pass desktop app.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        nomos.agents.skills.proton-pass = ./skill;

        home-manager.users.${host.user} = {
          home.packages = [
            pkgs.proton-pass-cli
          ]
          ++ lib.optional (!isDarwin && cfg.desktop) pkgs.proton-pass;

          programs.claude-code = lib.mkIf agentsCfg.claudeCode.enable {
            mutableSettings = true;
            settings.sandbox.excludedCommands = [ "pass-cli" ];
          };
        };
      }
      (lib.optionalAttrs isDarwin {
        assertions = [
          {
            assertion = !cfg.desktop || config.nomos.darwin.homebrew.enable;
            message = "nomos.passwords.desktop on macOS requires nomos.darwin.homebrew.enable = true.";
          }
        ];

        nomos.darwin.homebrew.casks = lib.mkIf cfg.desktop [ "proton-pass" ];
      })
    ]
  );
}
