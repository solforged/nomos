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
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFzx8q3c0W7mJnJwDzH0oZIQJTWsVFMEOAnxZIPkeFOW herdr-mobile"
        ];
      };
    };
  };
}
