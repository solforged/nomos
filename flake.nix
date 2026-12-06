{
  description = "nomos — clean-slate Nix fleet configuration (nix-darwin + NixOS)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
  };

  outputs =
    inputs@{ nixpkgs, ... }:
    let
      inherit (nixpkgs) lib;
      hosts = import ./hosts;
      mkSystem = import ./lib/mkSystem.nix { inherit inputs; };

      hostsByPlatform = platform: lib.filterAttrs (_: spec: spec.platform == platform) hosts;
    in
    {
      darwinConfigurations = lib.mapAttrs mkSystem (hostsByPlatform "darwin");
      nixosConfigurations = lib.mapAttrs mkSystem (hostsByPlatform "nixos");
    };
}
