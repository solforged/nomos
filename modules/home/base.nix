{ host, ... }:
{
  home-manager.users.${host.user} = {
    home = {
      username = host.user;
      homeDirectory = if host.platform == "darwin" then "/Users/${host.user}" else "/home/${host.user}";
      stateVersion = host.homeStateVersion;
    };
  };
}
