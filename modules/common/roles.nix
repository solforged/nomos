{
  config,
  host,
  lib,
  ...
}:
let
  role = config.nomos.role;
  isDarwin = host.platform == "darwin";
  isNixos = host.platform == "nixos";

  # Hardware-backed YubiKey FIDO2 SSH public keys (single owner for Git
  # allowedSigners and NixOS authorizedKeys).
  yubikeySshKeys = [
    "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIBzJPCh5Imo7llseHXUIl7+dYEW74juyN0KOtwqqO+znAAAABHNzaDo= yubikey-primary-signing"
    "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIHhYuYLvaiZ3yDfAd14B3j5n9MxiN/SEabke4hWBDd1ZAAAABHNzaDo= yubikey-backup-signing"
  ];
in
{
  options.nomos.role = lib.mkOption {
    type = lib.types.enum [
      "none"
      "workstation"
      "headless"
      "server"
    ];
    default = "none";
    description = ''
      High-level host role preset (all defaults remain overridable per host):
      - "none": no preset applied; enable individual modules explicitly
      - "workstation": full interactive desktop/laptop (agents, containers, editor, fonts, Herdr, passwords, YubiKey)
      - "headless": remote CLI/compute/build node (containers, editor, tailscaled daemon)
      - "server": minimal always-on infrastructure host (CLI, shell, Git/SSH, sops-nix, tailscaled daemon)
    '';
  };

  config = lib.mkMerge [
    {
      # Shared fleet identity defaults (one owner across all hosts).
      nomos = {
        git = {
          userName = lib.mkDefault "solforged";
          userEmail = lib.mkDefault "sol@sowilo.io";
          allowedSigners = lib.mkDefault yubikeySshKeys;
        };
      }
      // lib.optionalAttrs isNixos {
        nixos.authorizedKeys = lib.mkDefault yubikeySshKeys;
      };
    }
    (lib.mkIf (role != "none") {
      nomos = {
        cli.enable = lib.mkDefault true;
        git.enable = lib.mkDefault true;
        nh.enable = lib.mkDefault true;
        secrets.enable = lib.mkDefault true;
        shell.enable = lib.mkDefault true;
        ssh.enable = lib.mkDefault true;
      };
    })
    (lib.mkIf (role == "workstation") {
      nomos = {
        agents = {
          antigravity.enable = lib.mkDefault true;
          claudeCode.enable = lib.mkDefault true;
          codex.enable = lib.mkDefault true;
        };
        containers.enable = lib.mkDefault true;
        editor.enable = lib.mkDefault true;
        fonts.enable = lib.mkDefault true;
        git.signingKey = lib.mkDefault "~/.ssh/id_ed25519_sk_signing.pub";
        herdr = {
          enable = lib.mkDefault true;
          settings = {
            telemetry = lib.mkDefault false;
            font = lib.mkDefault "IoskeleyMonoTerm Nerd Font Mono";
            font_size = lib.mkDefault 12;
            font_ligatures = lib.mkDefault false;
            sounds.enabled = lib.mkDefault true;
            layouts.main.pane_gaps = lib.mkDefault "off";
          };
        };
        memoryWiki.enable = lib.mkDefault true;
        passwords.enable = lib.mkDefault true;
        ssh = {
          yubikey = lib.mkDefault true;
          githubIdentityFile = lib.mkDefault "~/.ssh/id_ed25519_github";
        };
        tailscale.mode = lib.mkDefault (if isDarwin then "app" else "daemon");
        terminalBrowser.enable = lib.mkDefault isDarwin;
      }
      // lib.optionalAttrs isDarwin {
        darwin = {
          homebrew = {
            enable = lib.mkDefault true;
            cleanup = lib.mkDefault "uninstall";
            casks = [
              "brave-browser"
              "obsidian"
              "signal"
            ];
          };
          sudo.enable = lib.mkDefault true;
          workstation.enable = lib.mkDefault true;
        };
      };
    })
    (lib.mkIf (role == "headless") {
      nomos = {
        containers.enable = lib.mkDefault true;
        editor.enable = lib.mkDefault true;
        herdr = {
          enable = lib.mkDefault true;
          desktop = lib.mkDefault false;
        };
        memoryWiki.enable = lib.mkDefault true;
        ssh.githubIdentityFile = lib.mkDefault "~/.ssh/id_ed25519_github";
        tailscale.mode = lib.mkDefault "daemon";
      }
      // lib.optionalAttrs isDarwin {
        darwin = {
          headless.enable = lib.mkDefault true;
          homebrew = {
            enable = lib.mkDefault true;
            cleanup = lib.mkDefault "uninstall";
          };
        };
      };
    })
    (lib.mkIf (role == "server") {
      nomos.tailscale.mode = lib.mkDefault "daemon";
    })
  ];
}
