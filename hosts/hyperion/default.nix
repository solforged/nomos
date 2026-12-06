{
  nomos = {
    role = "workstation";

    darwin = {
      homebrew.casks = [
        "calibre"
        "steam"
        "tinycast"
      ];

      tailnetSsh = {
        enable = true;
        authorizedKeys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMVrCjLXeuTgLhOM0L/k2LeFEIMtdmh7WL07lSaRQU6U herdr-mobile"
        ];
      };
    };
  };
}
