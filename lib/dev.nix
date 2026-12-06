{ self, pkgs }:
let
  prose = import ./vale.nix { inherit pkgs; };
  vale = pkgs.lib.getExe prose.vale;
in
{
  devShell = pkgs.mkShellNoCC {
    packages = [
      prose.vale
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

    # Fails only on error-level alerts (chat residue); warnings print.
    prose = pkgs.runCommand "check-prose" { } ''
      export HOME="$TMPDIR"
      cd ${self}
      find . -name '*.md' -not -path './styles/tests/*' -print0 \
        | xargs -0 ${vale} --config=${self}/.vale.ini --no-wrap
      touch "$out"
    '';

    # Every LLMTics rule fires on its fixtures; clean.md stays silent.
    vale-style = pkgs.runCommand "check-vale-style" { nativeBuildInputs = [ pkgs.jq ]; } ''
      export HOME="$TMPDIR"
      cd "$TMPDIR"
      cp ${self}/styles/tests/*.md .
      for _ in $(seq 200); do echo 'Plain words fill this line of prose.'; done > long.md
      printf '[*.md]\nBasedOnStyles = LLMTics\n' > .vale.ini
      ${vale} --output=JSON --minAlertLevel=suggestion --no-exit \
        tics.md headings.md long.md clean.md > alerts.json

      if jq -e 'has("clean.md")' alerts.json > /dev/null; then
        echo "clean.md raised alerts:"; jq '."clean.md"' alerts.json; exit 1
      fi
      ls ${prose.style}/share/vale/styles/LLMTics | sed 's/\.yml$//; s/^/LLMTics./' | sort > expected
      jq -r '[.[][] | .Check] | unique[]' alerts.json > fired
      diff -u expected fired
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

    prompt =
      pkgs.runCommand "check-prompt"
        {
          nativeBuildInputs = [
            pkgs.zsh
            pkgs.git
            pkgs.jujutsu
          ];
        }
        ''
          ${pkgs.zsh}/bin/zsh -f ${self}/modules/home/shell/prompt.test.zsh
          touch "$out"
        '';
  };
}
