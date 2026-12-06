{ self, pkgs }:
{
  devShell = pkgs.mkShellNoCC {
    packages = [
      pkgs.deadnix
      pkgs.nixd
      pkgs.nixfmt
      pkgs.nixfmt-tree
      pkgs.shellcheck
      pkgs.shfmt
      pkgs.statix
    ];
  };

  checks = {
    formatting = pkgs.runCommand "check-nix-formatting" { } ''
      find ${self} -name '*.nix' -exec ${pkgs.nixfmt}/bin/nixfmt --check {} +
      touch "$out"
    '';

    statix = pkgs.runCommand "check-statix" { } ''
      ${pkgs.statix}/bin/statix check ${self}
      touch "$out"
    '';

    deadnix = pkgs.runCommand "check-deadnix" { } ''
      ${pkgs.deadnix}/bin/deadnix --fail ${self}
      touch "$out"
    '';

    bootstrap-shell = pkgs.runCommand "check-bootstrap-shell" { } ''
      sh -n ${self}/bootstrap
      ${pkgs.shellcheck}/bin/shellcheck -s sh ${self}/bootstrap
      ${pkgs.shfmt}/bin/shfmt -i 4 -ci -d ${self}/bootstrap
      touch "$out"
    '';
  };
}
