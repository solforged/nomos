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

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    mitos = {
      url = "github:mitos-editor/mitos";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    memory-wiki = {
      url = "github:solforged/memory-wiki";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Private: fetched over SSH with the GitHub key. No inputs to follow.
    pi-mono.url = "git+ssh://git@github.com/solforged/pi-mono";

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secure Boot (nomos.nixos.secureBoot); see docs/secure-boot.md.
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ self, nixpkgs, ... }:
    let
      inherit (nixpkgs) lib;
      hosts = import ./hosts;
      mkSystem = import ./lib/mkSystem.nix { inherit inputs; };

      supportedSystems = [
        "aarch64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: lib.genAttrs supportedSystems (system: f nixpkgs.legacyPackages.${system});

      hostsByPlatform = platform: lib.filterAttrs (_: spec: spec.platform == platform) hosts;
    in
    {
      darwinConfigurations = lib.mapAttrs mkSystem (hostsByPlatform "darwin");
      nixosConfigurations = lib.mapAttrs mkSystem (hostsByPlatform "nixos");

      lib = {
        inherit mkSystem;
      };

      darwinModules.default = {
        imports = [
          ./modules/common
          ./modules/darwin
          ./modules/home
        ];
      };

      nixosModules.default = {
        imports = [
          ./modules/common
          ./modules/nixos
          ./modules/home
        ];
      };

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
      # Vale with the LLMTics style; other repos add it to their devShell and
      # opt in with `BasedOnStyles = LLMTics` in .vale.ini.
      packages = forAllSystems (
        pkgs:
        let
          prose = import ./lib/vale.nix { inherit pkgs; };
        in
        {
          inherit (prose) vale;
          vale-style-llmtics = prose.style;
        }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          provision = import ./lib/provision.nix {
            inherit pkgs self;
            inherit (inputs.disko.packages.${pkgs.stdenv.hostPlatform.system}) disko;
          };
        }
      );
      devShells = forAllSystems (pkgs: {
        default = (import ./lib/dev.nix { inherit self pkgs; }).devShell;
      });
      checks = forAllSystems (pkgs: (import ./lib/dev.nix { inherit self pkgs; }).checks);

      templates = {
        python = {
          path = ./templates/python;
          description = "Python dev shell with uv on Nix Python";
        };
        node = {
          path = ./templates/node;
          description = "Node.js dev shell with pnpm";
        };
        rust = {
          path = ./templates/rust;
          description = "Rust dev shell with rust-analyzer";
        };
      };
    };
}
