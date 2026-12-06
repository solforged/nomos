{ host, ... }:
{
  home = {
    username = host.user;
    homeDirectory = if host.platform == "darwin" then "/Users/${host.user}" else "/home/${host.user}";
    stateVersion = host.homeStateVersion;
  };

  programs.home-manager.enable = true;
}
