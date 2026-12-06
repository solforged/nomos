{ inputs }:

name: spec:
let
  host = spec // {
    inherit name;
  };
  specialArgs = {
    inherit inputs host;
  };
in
if host.platform == "darwin" then
  inputs.nix-darwin.lib.darwinSystem {
    inherit specialArgs;
    modules = [
      inputs.determinate.darwinModules.default
      inputs.nix-homebrew.darwinModules.nix-homebrew
      inputs.home-manager.darwinModules.home-manager
      ../modules/common
      ../modules/darwin
      ../modules/home
      ../hosts/${name}
    ];
  }
else if host.platform == "nixos" then
  inputs.nixpkgs.lib.nixosSystem {
    inherit specialArgs;
    modules = [
      inputs.home-manager.nixosModules.home-manager
      ../modules/common
      ../modules/nixos
      ../modules/home
      ../hosts/${name}
    ];
  }
else
  throw "nomos: host '${name}' has unsupported platform '${host.platform}' (expected \"darwin\" or \"nixos\")"
