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

**Rollback Stage 0 (macOS):** `sudo /nix/nix-installer uninstall`

## Stage 1: Evaluate and Activate a Host

Verify the flake without modifying the machine:

```sh
nix flake check
nix build .#darwinConfigurations.hyperion.system --no-link
```

First-time activation on macOS (before `darwin-rebuild` is on `PATH`):

```sh
sudo nix run nix-darwin/master#darwin-rebuild -- switch --flake .#hyperion
```

*(On an existing Mac, `nix-darwin` safely aborts if unmanaged files like `/etc/bashrc`, `/etc/zshrc`, `/etc/zshenv`, `/etc/nix/nix.custom.conf`, or `/etc/pam.d/sudo_local` exist; review and rename each to `*.before-nix-darwin`, then re-run.)*

Subsequent rebuilds:

```sh
sudo darwin-rebuild switch --flake .#hyperion
```

**Rollback Stage 1 (macOS):** `sudo darwin-rebuild switch --rollback`

## Layout

- `flake.nix` — thin entry point declaring inputs and wiring host outputs.
- `lib/mkSystem.nix` — single builder for both `darwinConfigurations` and `nixosConfigurations`.
- `hosts/default.nix` — fleet inventory (`platform`, `system`, `user`, state versions).
- `hosts/<name>/default.nix` — per-host module toggles.
- `modules/{common,darwin,nixos,home}/` — small, option-driven modules (`nomos.*`).
