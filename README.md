# nomos

Clean-slate Nix fleet configuration for macOS (`nix-darwin`) and NixOS hosts.

`nomos` is built in idempotent, rollbackable stages—every commit is a working snapshot starting from a bare Mac with no preinstalled developer tools.

## Usage

Verify Nix, host registration, formatting, linters, and flake evaluation without making changes:

```sh
./bootstrap --check
```

Install Nix (if absent on macOS) and activate this host's configuration (safe to re-run):

```sh
./bootstrap
```

Target a specific host from `hosts/default.nix` instead of auto-detecting from hostname:

```sh
./bootstrap --host hyperion
```

*(On an existing Mac's first `nix-darwin` activation, `nix-darwin` safely aborts if unmanaged files such as `/etc/bashrc`, `/etc/zshrc`, `/etc/zshenv`, `/etc/nix/nix.custom.conf`, or `/etc/pam.d/sudo_local` exist; review and rename each to `*.before-nix-darwin`, then re-run `./bootstrap`.)*

### Development

Format Nix files, run all checks, or enter the repo dev shell (`nixfmt`, `nixd`, `statix`, `deadnix`, `gitleaks`, `rumdl`, `vale`, `shellcheck`, `shfmt`):

```sh
nix fmt
nix flake check
nix develop
```

### Rollback

- **macOS generation:** `sudo darwin-rebuild switch --rollback`
- **NixOS generation:** `sudo nixos-rebuild switch --rollback`
- **Determinate Nix (macOS):** `sudo /nix/nix-installer uninstall`

## Layout

- `bootstrap` — idempotent POSIX entry point (Stage 0 Nix install + host activation).
- `flake.nix` — thin entry point declaring inputs and wiring host outputs.
- `lib/mkSystem.nix` — single builder for both `darwinConfigurations` and `nixosConfigurations`.
- `lib/dev.nix` — repo dev shell and automated `nix flake check` gates.
- `styles/LLMTics/` — Vale style for LLM prose tics (packaged by `lib/vale.nix`).
- `hosts/default.nix` — fleet inventory (`platform`, `system`, `user`, state versions).
- `hosts/<name>/default.nix` — per-host module toggles.
- `modules/{common,darwin,nixos,home}/` — small, option-driven modules (`nomos.*`).
- `templates/` — per-project devShell flakes (`nix flake init -t nomos#<python|node|rust>`).
- `docs/containers.md` — Sandboxed development containers (`devbox`) guide.
- `docs/yubikey.md` — YubiKey provisioning and recovery runbook.
