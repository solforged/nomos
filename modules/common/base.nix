{
  config,
  host,
  lib,
  ...
}:
{
  options.nomos.allowUnfreePackages = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Unfree nixpkgs package names explicitly allowed on this host.";
  };

  config.nixpkgs = {
    hostPlatform = host.system;
    config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) config.nomos.allowUnfreePackages;
  };
}
