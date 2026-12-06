{
  nomos = {
    darwin = {
      sudo.enable = true;
      workstation.enable = true;
    };
    agents.antigravity.enable = true;
    shell.enable = true;
    ssh = {
      enable = true;
      yubikey = true;
      githubIdentityFile = "~/.ssh/id_ed25519_github";
    };
    git = {
      enable = true;
      userName = "solforged";
      userEmail = "sol@sowilo.io";
      signingKey = "~/.ssh/id_ed25519_sk_signing.pub";
    };
  };
}
