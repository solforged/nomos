# nomos

Clean-slate Nix fleet configuration for macOS (`nix-darwin`) and NixOS hosts.

`nomos` is built in idempotent, rollbackable stages—every commit is a working snapshot starting from a bare Mac with no preinstalled developer tools.

## Stage 0: Bootstrap Nix

Check current state without modifying the machine:

```sh
./bootstrap --check
```

Install Determinate Nix (safe to re-run; exits cleanly if already installed):

```sh
./bootstrap
```

Open a new shell after installation so `nix` is on `PATH` (or source `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh`).

### Rollback

Determinate Nix records every change in `/nix/receipt.json`. To revert Stage 0 completely on macOS:

```sh
sudo /nix/nix-installer uninstall
```

## Planned Architecture

Once Nix is present on the host, subsequent commits layer in the flake and module tree incrementally:

- **Plain flake + option-driven modules:** small, single-concern modules under `modules/{common,nixos,darwin,home}` declaring typed `nomos.*` options.
- **Single host registry and builder:** `hosts/default.nix` + `lib/mkSystem.nix` derive both `darwinConfigurations` and `nixosConfigurations` from one source of truth.
- **Integrated Home Manager:** wired into system rebuilds across all hosts from the start.
- **Determinate Nix on macOS:** managed cleanly alongside `nix-darwin` via `determinate.darwinModules.default`.
