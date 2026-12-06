{
  config,
  inputs,
  host,
  lib,
  ...
}:
{
  options.nomos.home = lib.mkOption {
    type = lib.types.deferredModule;
    default = { };
    description = "Home Manager module configuration for the host's primary user.";
  };

  config.home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "nomos-backup";
    extraSpecialArgs = {
      inherit inputs host;
    };
    sharedModules = [ ../home ];
    users.${host.user}.imports = [ config.nomos.home ];
  };
}
