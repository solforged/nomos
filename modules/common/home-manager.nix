{ inputs, host, ... }:
{
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "nomos-backup";
    extraSpecialArgs = {
      inherit inputs host;
    };
  };
}
