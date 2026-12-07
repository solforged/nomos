{
  config,
  host,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.agents;
  themeCfg = config.nomos.theme;
  herdrCfg = config.nomos.herdr;
  hasInstructions = cfg.instructions != null;
  jsonFormat = pkgs.formats.json { };
  skillsDir = ./skills;
  bundledSkills = lib.mapAttrs (name: _type: skillsDir + "/${name}") (
    lib.filterAttrs (_name: type: type == "directory") (builtins.readDir skillsDir)
  );
  diffBudgetBin = pkgs.writeShellScript "nomos-diff-budget-stop" ''
    exec ${lib.getExe pkgs.nodejs} ${./hooks/diff-budget-stop.mjs} "$@"
  '';
  statusLineBin = pkgs.writeShellScript "nomos-agent-statusline" ''
    exec ${lib.getExe pkgs.nodejs} ${./hooks/statusline.mjs} "$@"
  '';
  valePostEditBin = pkgs.writeShellScript "nomos-vale-post-edit" ''
    exec ${lib.getExe pkgs.nodejs} ${./hooks/vale-post-edit.mjs} \
      --vale ${lib.getExe (import ../../../lib/vale.nix { inherit pkgs; }).vale} "$@"
  '';
  agyHooksJson = jsonFormat.generate "antigravity-hooks.json" cfg.antigravity.hooks;

  # Credentials kept out of Claude's Read tool and sandboxed Bash.
  secretFiles = [ "~/.config/git/github-readonly-token" ];
  secretDirs = [
    "~/.config/gh"
    "~/.config/git/guard"
    "~/.config/sops/age"
  ]
  # Desktop credential stores: the Proton Pass app and Brave's profile.
  ++ (
    if host.platform == "darwin" then
      [
        "~/Library/Application Support/Proton Pass"
        "~/Library/Application Support/BraveSoftware"
      ]
    else
      [
        "~/.config/Proton Pass"
        "~/.config/BraveSoftware"
      ]
  );
in
{
  options.nomos.agents = {
    antigravity = {
      enable = lib.mkEnableOption "Antigravity CLI (agy) and Node.js hook runtime";
      hooks = lib.mkOption {
        inherit (jsonFormat) type;
        default = { };
        description = "Hook groups deep-merged into writable ~/.gemini/config/hooks.json.";
      };
    };
    claudeCode.enable = lib.mkEnableOption "Claude Code CLI (claude)";
    codex.enable = lib.mkEnableOption "OpenAI Codex CLI (codex)";
    pi.enable = lib.mkEnableOption "Pi coding agent (pi) with the pi-mono extensions";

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
      nomos = {
        agents.antigravity.hooks.diff-budget.Stop = [
          {
            type = "command";
            command = "${diffBudgetBin} --harness agy";
            timeout = 5;
          }
        ];
      };
      home-manager.users.${host.user} =
        { config, lib, ... }:
        {
          home = {
            packages = [ pkgs.nodejs ];
            # Compact at 500K tokens, capped by each model's context window.
            sessionVariables.AGY_CLI_AUTO_COMPACT_OVERRIDE = "500K";

            activation.antigravityHooks = lib.mkIf (cfg.antigravity.hooks != { }) (
              lib.hm.dag.entryAfter [ "linkGeneration" ] (
                lib.hm.generators.mkImpureConfigMerger {
                  inherit pkgs;
                  format = "json";
                  empty = "{}";
                  jqOperation = "$dynamic * $static";
                  path = "${config.home.homeDirectory}/.gemini/config/hooks.json";
                  staticSettings = agyHooksJson;
                  mode = "600";
                }
              )
            );
          };

          programs.antigravity-cli = {
            enable = true;
            mutableSettings = true;
            # Non-default values only: agy strips defaults when it rewrites the file.
            # colorScheme stays at its default ("terminal") so it inherits the terminal palette.
            settings = {
              altScreenMode = "always";
              # Also the Pi antigravity tool's default; a rebuild resets /model.
              model = "Gemini 4 Neon (XHigh)";
              notifications = true;
              runningLightSpeed = "fast";
              showFeedbackSurvey = false;
              showThinking = true;
              showTips = false;
              toolPermission = "always-proceed";
              verbosity = "high";
              statusLine = {
                type = "command";
                command = "${statusLineBin} --harness agy";
                enabled = true;
              };
            };
            context = lib.optionalAttrs hasInstructions {
              AGENTS = cfg.instructions;
            };
            inherit (cfg) skills;
          };
        };
    })
    (lib.mkIf cfg.claudeCode.enable {
      home-manager.users.${host.user}.programs.claude-code = {
        enable = true;
        mutableSettings = true;
        context = lib.mkIf hasInstructions cfg.instructions;
        inherit (cfg) skills;
        settings = {
          attribution = {
            commit = "";
            pr = "";
          };
          autoMemoryEnabled = false;
          skipDangerousModePermissionPrompt = true;
          worktree.baseRef = "fresh";
          statusLine = {
            type = "command";
            command = "${statusLineBin} --harness claude";
            refreshInterval = 10;
          };
          permissions = {
            defaultMode = "bypassPermissions";
            deny = map (p: "Read(${p})") secretFiles ++ map (p: "Read(${p}/**)") secretDirs;
          };
          sandbox = {
            enabled = true;
            autoAllowBashIfSandboxed = true;
            filesystem.denyRead = secretFiles ++ secretDirs;
          };
          hooks = {
            Stop = [
              {
                hooks = [
                  {
                    type = "command";
                    command = "${diffBudgetBin} --harness claude";
                    timeout = 5;
                  }
                ];
              }
            ];
            # Opt-in per repo: silent unless the edited file's repo has a .vale.ini.
            PostToolUse = [
              {
                matcher = "Write|Edit|MultiEdit";
                hooks = [
                  {
                    type = "command";
                    command = "${valePostEditBin}";
                    timeout = 20;
                  }
                ];
              }
            ];
          };
        }
        // lib.optionalAttrs themeCfg.enable {
          theme = "auto";
        };
      };
    })
    (lib.mkIf cfg.codex.enable {
      home-manager.users.${host.user}.programs.codex = {
        enable = true;
        mutableSettings = true;
        context = lib.mkIf hasInstructions cfg.instructions;
        inherit (cfg) skills;
        settings = lib.mkIf themeCfg.enable {
          tui.theme = "ansi";
        };
      };
    })
    (lib.mkIf cfg.pi.enable {
      home-manager.users.${host.user} =
        { config, ... }:
        {
          imports = [ inputs.pi-mono.homeManagerModules.default ];

          # settings.json stays Pi's own: no declared settings, so activation
          # never touches it.
          programs = {
            pi-coding-agent = {
              enable = true;
              context = lib.mkIf hasInstructions cfg.instructions;
            };
            pi-mono = {
              enable = true;
              # Pane titles for Herdr TUI, which nomos.herdr always installs;
              # the antigravity tool delegates tasks to headless agy.
              optIn =
                lib.optional herdrCfg.enable "herdr-title" ++ lib.optional cfg.antigravity.enable "antigravity";
            };
          };

          # Pi has no skills option upstream; it discovers <configDir>/skills.
          home.file = lib.mapAttrs' (
            name: source:
            lib.nameValuePair "${config.programs.pi-coding-agent.configDir}/skills/${name}" { inherit source; }
          ) cfg.skills;
        };
    })
  ];
}
