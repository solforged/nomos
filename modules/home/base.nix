{
  host,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  home-manager.users.${host.user} =
    { config, ... }:
    {
      config = {
        xdg.enable = true;

        home = {
          username = host.user;
          homeDirectory = if host.platform == "darwin" then "/Users/${host.user}" else "/home/${host.user}";
          stateVersion = host.homeStateVersion;

          sessionVariables = {
            CARGO_HOME = "${config.xdg.dataHome}/cargo";
            DOCKER_CONFIG = "${config.xdg.configHome}/docker";
            GNUPGHOME = "${config.xdg.dataHome}/gnupg";
            GOMODCACHE = "${config.xdg.cacheHome}/go/mod";
            GOPATH = "${config.xdg.dataHome}/go";
            KUBECACHEDIR = "${config.xdg.cacheHome}/kube";
            KUBECONFIG = "${config.xdg.configHome}/kube/config";
            LESSHISTFILE = "${config.xdg.stateHome}/less_history";
            NODE_REPL_HISTORY = "${config.xdg.stateHome}/node_repl_history";
            NPM_CONFIG_CACHE = "${config.xdg.cacheHome}/npm";
            NPM_CONFIG_USERCONFIG = "${config.xdg.configHome}/npm/npmrc";
            PYTHON_HISTORY = "${config.xdg.stateHome}/python_history";
            RUSTUP_HOME = "${config.xdg.dataHome}/rustup";
            SQLITE_HISTORY = "${config.xdg.stateHome}/sqlite_history";
            VIMINIT = "set viminfofile=${config.xdg.stateHome}/viminfo";
          };
        };

        # Pin `nomos` in the user flake registry to this generation so
        # `nix flake init -t nomos#<template>` works offline.
        nix.registry.nomos.flake = inputs.nomos or inputs.self;
      };
    }
    // lib.optionalAttrs (host.platform == "darwin") {
      # Show Home Manager launchd agents under recognizable nomos-<name> entries
      # in macOS Login Items & Extensions instead of anonymous "/bin/sh" wrappers.
      options.launchd.agents = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule (
            { name, ... }:
            {
              waitForNixStore = lib.mkDefault false;
              launcher = {
                name = lib.mkDefault "nomos-${name}";
                shell = lib.mkDefault pkgs.runtimeShell;
              };
            }
          )
        );
      };
    };
}
