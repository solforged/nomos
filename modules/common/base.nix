{ host, ... }:
{
  config.nixpkgs = {
    hostPlatform = host.system;
    config.allowUnfree = true;
  };
}
