{ pkgs }:
let
  # Laid out like nixpkgs `valeStyles` so it composes with
  # `vale.withStyles (s: [ s.proselint style ])`.
  style = pkgs.runCommand "vale-style-llmtics" { } ''
    mkdir -p "$out/share/vale/styles"
    cp -R ${../styles/LLMTics} "$out/share/vale/styles/LLMTics"
  '';
in
{
  inherit style;
  vale = pkgs.vale.withStyles (_: [ style ]);
}
