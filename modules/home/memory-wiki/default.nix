{
  config,
  host,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.memoryWiki;
  agentsCfg = config.nomos.agents;
  isDarwin = host.platform == "darwin";
  launchdDomain = if config.nomos.role == "headless" then "user" else "gui";
  wikiPkg = inputs.memory-wiki.packages.${host.system}.default;
  wikiBin = lib.getExe wikiPkg;
  # Register the wiki as a vault wherever this host installs Obsidian.
  hasObsidian =
    isDarwin
    && config.nomos.darwin.homebrew.enable
    && lib.elem "obsidian" config.nomos.darwin.homebrew.casks;

  jobPath = lib.concatStringsSep ":" [
    (lib.makeBinPath [
      pkgs.age
      pkgs.git
      pkgs.nodejs
      pkgs.openssh
      wikiPkg
    ])
    "/etc/profiles/per-user/${host.user}/bin"
    "/run/current-system/sw/bin"
    "/usr/bin"
    "/bin"
  ];
in
{
  options.nomos.memoryWiki = {
    enable = lib.mkEnableOption "memory-wiki CLI, agent skills, hooks, and background schedules";

    sync = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Run background git sync for the default memory-wiki space.";
      };

      interval = lib.mkOption {
        type = lib.types.ints.positive;
        default = 600;
        description = "Polling interval in seconds for wiki sync.";
      };

      throttle = lib.mkOption {
        type = lib.types.ints.positive;
        default = 15;
        description = "Debounce interval in seconds for macOS launchd WatchPaths.";
      };
    };

    dream = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Run scheduled wiki dream consolidation or leaf digest jobs.";
      };

      schedule = lib.mkOption {
        type = lib.types.enum [
          "hourly"
          "overnight"
        ];
        default = "hourly";
        description = ''
          Schedule cadence for wiki dream:
          - "hourly": leaf hosts uploading hourly session digests
          - "overnight": primary/standalone dreamer running at 03:15 and 05:00 local time
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    nomos.agents = {
      skills = {
        memory-wiki = "${inputs.memory-wiki}/skills/memory-wiki";
        park = "${inputs.memory-wiki}/skills/park";
        wiki-sync = "${inputs.memory-wiki}/skills/wiki-sync";
      };

      antigravity.hooks.memory-wiki = lib.mkIf agentsCfg.antigravity.enable {
        SessionStart = [
          {
            type = "command";
            command = "${wikiBin} hook agy";
            timeout = 5;
          }
        ];
        PreInvocation = [
          {
            type = "command";
            command = "${wikiBin} hook agy";
            timeout = 5;
          }
        ];
        PreToolUse = [
          {
            matcher = "run_command|run_workflow|read_file|write_file|edit_file|view_file|write_to_file|replace_file_content|multi_replace_file_content|grep_search|find_by_name|list_dir";
            hooks = [
              {
                type = "command";
                command = "${wikiBin} hook agy";
                timeout = 5;
              }
            ];
          }
        ];
      };
    };

    home-manager.users.${host.user} =
      { config, lib, ... }:
      let
        wikiDataDir = "${config.xdg.dataHome}/memory-wiki";
        wikiCacheDir = "${config.xdg.cacheHome}/memory-wiki";
        commonEnv = {
          PATH = jobPath;
          MEMORY_WIKI_DEFAULT_ONLY = "1";
          GIT_TERMINAL_PROMPT = "0";
        };
        # Encrypted areas and local config: agents may write the default
        # space only. Claude reads a leading "/" as settings-relative, so
        # spell these from ~/.
        wikiDirRule = "~/${lib.removePrefix "${config.home.homeDirectory}/" wikiDataDir}";
        privateDirs = map (name: "${wikiDirRule}/${name}") [
          ".vaults"
          "personal"
          "work"
        ];
        localConfig = "${wikiDirRule}/.memory-wiki.local.yml";
        privatePaths = privateDirs ++ [ localConfig ];
        privateRules = map (p: "${p}/**") privateDirs ++ [ localConfig ];
        obsidianVault = (pkgs.formats.json { }).generate "obsidian-memory-wiki-vault.json" {
          # Obsidian keys vaults by a 16-hex-digit id; this one spells "memorywi".
          vaults."6d656d6f72797769" = {
            path = wikiDataDir;
            open = true;
          };
        };
      in
      {
        home = {
          packages = [ wikiPkg ];

          activation = {
            memoryWikiCacheDirs = lib.mkIf (isDarwin && (cfg.sync.enable || cfg.dream.enable)) (
              lib.hm.dag.entryBefore [ "setupLaunchAgents" ] ''
                run mkdir -p ${lib.escapeShellArg "${wikiCacheDir}/sync"} ${lib.escapeShellArg "${wikiCacheDir}/dream"}
              ''
            );

            memoryWikiObsidianVault = lib.mkIf hasObsidian (
              lib.hm.dag.entryAfter [ "linkGeneration" ] (
                lib.hm.generators.mkImpureConfigMerger {
                  inherit pkgs;
                  format = "json";
                  empty = "{}";
                  jqOperation = "$dynamic * $static";
                  path = "${config.home.homeDirectory}/Library/Application Support/obsidian/obsidian.json";
                  staticSettings = obsidianVault;
                  mode = "600";
                }
              )
            );
          };
        };

        programs.claude-code = lib.mkIf agentsCfg.claudeCode.enable {
          mutableSettings = true;
          settings = {
            env.MEMORY_WIKI_DEFAULT_ONLY = "1";
            permissions.deny = map (p: "Read(${p})") privateRules ++ map (p: "Edit(${p})") privateRules;
            sandbox.filesystem = {
              allowWrite = [ wikiDirRule ];
              denyRead = privatePaths;
              denyWrite = privatePaths;
            };
            hooks = {
              SessionStart = [
                {
                  hooks = [
                    {
                      type = "command";
                      command = "${wikiBin} hook claude";
                      timeout = 5;
                    }
                  ];
                }
              ];
              UserPromptSubmit = [
                {
                  hooks = [
                    {
                      type = "command";
                      command = "${wikiBin} hook claude";
                      timeout = 5;
                    }
                  ];
                }
              ];
              PreToolUse = [
                {
                  matcher = "Bash|Read|Edit|Write|MultiEdit|NotebookEdit|Grep|Glob";
                  hooks = [
                    {
                      type = "command";
                      command = "${wikiBin} hook claude";
                      timeout = 5;
                    }
                  ];
                }
              ];
            };
          };
        };

        launchd.agents = lib.mkIf isDarwin {
          memory-wiki-sync = lib.mkIf cfg.sync.enable {
            enable = true;
            domain = launchdDomain;
            config = {
              ProgramArguments = [
                "${wikiPkg}/libexec/io.sowilo.memory-wiki.sync"
                wikiBin
                "sync"
              ];
              WatchPaths = [
                "${wikiDataDir}/.git/refs/heads"
                "${wikiDataDir}/.git/packed-refs"
              ];
              StartInterval = cfg.sync.interval;
              ThrottleInterval = cfg.sync.throttle;
              EnvironmentVariables = commonEnv;
              ProcessType = "Background";
              LowPriorityIO = true;
              Nice = 10;
              StandardOutPath = "${wikiCacheDir}/sync/launchd.log";
              StandardErrorPath = "${wikiCacheDir}/sync/launchd.log";
            };
          };

          memory-wiki-dream = lib.mkIf cfg.dream.enable {
            enable = true;
            domain = launchdDomain;
            config = {
              ProgramArguments = [
                "${wikiPkg}/libexec/io.sowilo.memory-wiki.dream"
                wikiBin
                "dream"
              ];
              EnvironmentVariables = commonEnv;
              ProcessType = "Background";
              LowPriorityIO = true;
              Nice = 10;
              StandardOutPath = "${wikiCacheDir}/dream/launchd.log";
              StandardErrorPath = "${wikiCacheDir}/dream/launchd.log";
            }
            // (
              if cfg.dream.schedule == "hourly" then
                { StartInterval = 3600; }
              else
                {
                  StartCalendarInterval = [
                    {
                      Hour = 3;
                      Minute = 15;
                    }
                    {
                      Hour = 5;
                      Minute = 0;
                    }
                  ];
                }
            );
          };
        };

        systemd.user = lib.mkIf (!isDarwin) {
          services = {
            memory-wiki-sync = lib.mkIf cfg.sync.enable {
              Unit.Description = "Sync default memory-wiki Git repository";
              Service = {
                Type = "oneshot";
                ExecStart = "${wikiBin} sync";
                Environment = lib.mapAttrsToList (k: v: "${k}=${v}") commonEnv;
                Nice = 10;
                IOSchedulingClass = "idle";
              };
            };

            memory-wiki-dream = lib.mkIf cfg.dream.enable {
              Unit.Description = "Run scheduled memory-wiki dream job";
              Service = {
                Type = "oneshot";
                ExecStart = "${wikiBin} dream";
                Environment = lib.mapAttrsToList (k: v: "${k}=${v}") commonEnv;
                Nice = 10;
                IOSchedulingClass = "idle";
              };
            };
          };

          timers = {
            memory-wiki-sync = lib.mkIf cfg.sync.enable {
              Unit.Description = "Periodic memory-wiki default-space sync";
              Timer = {
                OnBootSec = "2m";
                OnUnitActiveSec = "${toString cfg.sync.interval}s";
              };
              Install.WantedBy = [ "timers.target" ];
            };

            memory-wiki-dream = lib.mkIf cfg.dream.enable {
              Unit.Description = "Scheduled memory-wiki dream timer";
              Timer =
                if cfg.dream.schedule == "hourly" then
                  {
                    OnBootSec = "15m";
                    OnUnitActiveSec = "1h";
                  }
                else
                  {
                    OnCalendar = [
                      "*-*-* 03:15:00"
                      "*-*-* 05:00:00"
                    ];
                    Persistent = true;
                  };
              Install.WantedBy = [ "timers.target" ];
            };
          };
        };
      };
  };
}
