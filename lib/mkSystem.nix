{ inputs }:

name: spec:
let
  extraInputs = spec.extraInputs or { };
  hostModules = spec.modules or [ ../hosts/${name} ];
  extraModules = spec.extraModules or [ ];
  host =
    builtins.removeAttrs spec [
      "extraInputs"
      "extraModules"
      "modules"
      "self"
    ]
    // {
      inherit name;
    };
  specialArgs = {
    inputs =
      inputs
      // extraInputs
      // {
        nomos = inputs.self;
        self = spec.self or inputs.self;
      };
    inherit host;
  };
in
if host.platform == "darwin" then
  inputs.nix-darwin.lib.darwinSystem {
    inherit specialArgs;
    modules = [
      inputs.determinate.darwinModules.default
      inputs.nix-homebrew.darwinModules.nix-homebrew
      inputs.home-manager.darwinModules.home-manager
      inputs.sops-nix.darwinModules.sops
      ../modules/common
      ../modules/darwin
      ../modules/home
    ]
    ++ hostModules
    ++ extraModules;
  }
else if host.platform == "nixos" then
  inputs.nixpkgs.lib.nixosSystem {
    inherit specialArgs;
    modules = [
      inputs.disko.nixosModules.disko
      inputs.lanzaboote.nixosModules.lanzaboote
      inputs.home-manager.nixosModules.home-manager
      inputs.sops-nix.nixosModules.sops
      ../modules/common
      ../modules/nixos
      ../modules/home
    ]
    ++ hostModules
    ++ extraModules;
  }
else
  throw "nomos: host '${name}' has unsupported platform '${host.platform}' (expected \"darwin\" or \"nixos\")"
