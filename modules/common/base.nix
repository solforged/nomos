{ host, ... }:
{
  nixpkgs.hostPlatform = host.system;
}
