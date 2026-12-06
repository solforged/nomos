{ self, pkgs }:
{
  devShell = pkgs.mkShellNoCC {
    packages = [
      pkgs.deadnix
      pkgs.gitleaks
      pkgs.nixd
      pkgs.nixfmt
      pkgs.nixfmt-tree
      pkgs.rumdl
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

    secrets = pkgs.runCommand "check-secrets" { } ''
      ${pkgs.gitleaks}/bin/gitleaks dir --no-banner --redact --verbose --log-level=warn ${self}
      touch "$out"
    '';

    markdown = pkgs.runCommand "check-markdown" { } ''
      ${pkgs.rumdl}/bin/rumdl check --config ${self}/.rumdl.toml --no-cache ${self}
      touch "$out"
    '';

    shell-scripts = pkgs.runCommand "check-shell-scripts" { } ''
      for script in ${self}/bootstrap ${self}/modules/home/git/pre-push ${self}/modules/home/git/git-sign ${self}/modules/home/ssh/ssh-askpass-keychain ${self}/modules/home/containers/devbox; do
        sh -n "$script"
        ${pkgs.shellcheck}/bin/shellcheck -s sh "$script"
        ${pkgs.shfmt}/bin/shfmt -i 4 -ci -d "$script"
      done
      for zsh_file in ${self}/modules/home/shell/*.zsh; do
        ${pkgs.zsh}/bin/zsh -n "$zsh_file"
      done
      touch "$out"
    '';

    herdr-bridge = pkgs.runCommand "check-herdr-bridge" { } ''
      ${pkgs.nodejs}/bin/node --test ${self}/modules/home/terminal-browser/herdr-bridge.test.mjs
      touch "$out"
    '';
  };
}
