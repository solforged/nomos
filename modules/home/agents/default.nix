{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.agents;
  hasInstructions = cfg.instructions != null;
  skillsDir = ./skills;
  bundledSkills = lib.mapAttrs (name: _type: skillsDir + "/${name}") (
    lib.filterAttrs (_name: type: type == "directory") (builtins.readDir skillsDir)
  );
in
{
  options.nomos.agents = {
    antigravity.enable = lib.mkEnableOption "Antigravity CLI (agy) and Node.js hook runtime";
    claudeCode.enable = lib.mkEnableOption "Claude Code CLI (claude)";
    codex.enable = lib.mkEnableOption "OpenAI Codex CLI (codex)";

    instructions = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = ./AGENTS.md;
      description = "Global agent instructions file wired to all enabled harnesses.";
    };

    skills = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      description = "Skill directories or store paths wired to all enabled harnesses.";
    };
  };

  config = lib.mkMerge [
    {
      nomos.agents.skills = lib.mapAttrs (_: lib.mkDefault) bundledSkills;
    }
    (lib.mkIf cfg.antigravity.enable {
      nomos.allowUnfreePackages = [ "antigravity-cli" ];
      home-manager.users.${host.user} = {
        home.packages = [ pkgs.nodejs ];
        programs.antigravity-cli = {
          enable = true;
          context = lib.optionalAttrs hasInstructions {
            AGENTS = cfg.instructions;
          };
          inherit (cfg) skills;
        };
      };
    })
    (lib.mkIf cfg.claudeCode.enable {
      nomos.allowUnfreePackages = [ "claude-code" ];
      home-manager.users.${host.user}.programs.claude-code = {
        enable = true;
        context = lib.mkIf hasInstructions cfg.instructions;
        inherit (cfg) skills;
      };
    })
    (lib.mkIf cfg.codex.enable {
      home-manager.users.${host.user}.programs.codex = {
        enable = true;
        context = lib.mkIf hasInstructions cfg.instructions;
        inherit (cfg) skills;
      };
    })
  ];
}
