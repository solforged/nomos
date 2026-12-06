{
  nomos = {
    darwin = {
      homebrew = {
        enable = true;
        cleanup = "uninstall";
        casks = [
          "brave-browser"
          "calibre"
          "obsidian"
          "signal"
          "steam"
          "tinycast"
        ];
      };
      sudo.enable = true;
      workstation.enable = true;
    };
    agents = {
      antigravity.enable = true;
      claudeCode.enable = true;
      codex.enable = true;
    };
    cli.enable = true;
    containers.enable = true;
    editor.enable = true;
    fonts.enable = true;
    herdr = {
      enable = true;
      settings = {
        telemetry = false;
        font = "IoskeleyMonoTerm Nerd Font Mono";
        font_size = 12;
        font_ligatures = false;
        sounds.enabled = true;
        layouts.main.pane_gaps = "off";
      };
    };
    passwords.enable = true;
    secrets.enable = true;
    shell.enable = true;
    ssh = {
      enable = true;
      yubikey = true;
      githubIdentityFile = "~/.ssh/id_ed25519_github";
    };
    tailscale.mode = "app";
    git = {
      enable = true;
      userName = "solforged";
      userEmail = "sol@sowilo.io";
      signingKey = "~/.ssh/id_ed25519_sk_signing.pub";
      allowedSigners = [
        "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIBzJPCh5Imo7llseHXUIl7+dYEW74juyN0KOtwqqO+znAAAABHNzaDo= yubikey-primary-signing"
        "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIHhYuYLvaiZ3yDfAd14B3j5n9MxiN/SEabke4hWBDd1ZAAAABHNzaDo= yubikey-backup-signing"
      ];
    };
  };
}
