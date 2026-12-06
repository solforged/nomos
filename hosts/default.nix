# Fleet inventory: single source of truth for host metadata.
{
  amarna = {
    platform = "nixos";
    system = "x86_64-linux";
    user = "admin";
    nixosStateVersion = "26.11";
    homeStateVersion = "26.11";
  };

  aster = {
    platform = "darwin";
    system = "aarch64-darwin";
    user = "admin";
    darwinStateVersion = 6;
    homeStateVersion = "26.11";
  };

  hyperion = {
    platform = "darwin";
    system = "aarch64-darwin";
    user = "admin";
    darwinStateVersion = 6;
    homeStateVersion = "26.11";
  };

  sigil = {
    platform = "darwin";
    system = "aarch64-darwin";
    user = "admin";
    darwinStateVersion = 6;
    homeStateVersion = "26.11";
  };
}
