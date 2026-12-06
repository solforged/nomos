{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.agents;
in
{
  options.nomos.agents = {
    antigravity.enable = lib.mkEnableOption "Antigravity CLI (agy) and Node.js hook runtime";
    claudeCode.enable = lib.mkEnableOption "Claude Code CLI (claude)";
    codex.enable = lib.mkEnableOption "OpenAI Codex CLI (codex)";
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.antigravity.enable {
      nomos.allowUnfreePackages = [ "antigravity-cli" ];
      home-manager.users.${host.user}.home.packages = [
        pkgs.antigravity-cli
        pkgs.nodejs
      ];
    })
    (lib.mkIf cfg.claudeCode.enable {
      nomos.allowUnfreePackages = [ "claude-code" ];
      home-manager.users.${host.user}.home.packages = [ pkgs.claude-code ];
    })
    (lib.mkIf cfg.codex.enable {
      home-manager.users.${host.user}.home.packages = [ pkgs.codex ];
    })
  ];
}
