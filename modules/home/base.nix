{
  host,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  home-manager.users.${host.user} = {
    config.home = {
      username = host.user;
      homeDirectory = if host.platform == "darwin" then "/Users/${host.user}" else "/home/${host.user}";
      stateVersion = host.homeStateVersion;
    };

    # Pin `nomos` in the user flake registry to this generation so
    # `nix flake init -t nomos#<template>` works offline.
    config.nix.registry.nomos.flake = inputs.self;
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
