{ inputs, host, ... }:
{
  determinateNix = {
    enable = true;
    customSettings.use-xdg-base-directories = true;
  };

  system = {
    primaryUser = host.user;
    stateVersion = host.darwinStateVersion;
    configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
  };

  users.users.${host.user} = {
    name = host.user;
    home = "/Users/${host.user}";
  };
}
