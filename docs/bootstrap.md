# Bootstrap, adoption, and rollback

This repository separates application dotfiles (`config/`), user helpers (`bin/`), domain modules (`modules/`), and host overrides (`hosts/`), wired through `.config/mise/conf.d/` so one checkout works for local workstations, SSH pushes (`mise bootstrap remote`), and signed pulls (`mise bootstrap pull`).

## Repository layout

```text
.
├── bootstrap             # Stage 0: install mise, adopt .config/mise, apply
├── mise.toml             # Repo tasks and [bootstrap.remote] host inventory
├── .miserc.toml          # Symlink to .config/mise/miserc.toml for project runs
├── hk.pkl                # Repo linters and Git hooks (hk)
├── fnox.toml             # Pure-age + YubiKey PIV secrets manifest (fnox)
├── bin/                  # Executable user helper scripts
├── config/               # Application dotfiles grouped by tool
├── modules/              # Domain modules (base, shell, editors, ai, security, dev, apps, services, system)
├── hosts/                # Per-host overrides and host-owned files
├── styles/               # Vale LLMTics prose style rules and fixtures
├── templates/            # Starter mise.toml manifests (bun, node, python, rust)
├── tasks/                # File tasks with #USAGE specs
└── .config/mise/         # Adopted as ~/.config/mise (miserc.toml, config.toml, conf.d symlinks)
```

For a new project, copy the matching template to its root, then run `mise lock` and commit the lockfile. The Bun and Node (pnpm) templates use `mise run install` with an existing dependency lock. For Python, `mise run sync` lets uv create `.venv` with mise's interpreter. Rust builds share the Mr Boxington cache.

## Fresh machine (one-shot)

On a fresh macOS or Linux host, `bootstrap` can run directly over HTTPS without cloning first:

```sh
curl -fsSL https://raw.githubusercontent.com/solforged/nomos/main/bootstrap | sh
curl -fsSL https://raw.githubusercontent.com/solforged/nomos/main/bootstrap | sh -s -- --host hyperion
```

On a bare Mac without Xcode Command Line Tools, `bootstrap` installs `mise` via `https://mise.run`, runs `mise bootstrap macos command-line-tools apply` (using `softwareupdate` without the GUI dialog), clones `nomos` into `~/src/nomos` (override with `--dir` or `NOMOS_DIR`), moves any conflicting `~/.config/mise` or managed symlink targets into sibling `*.pre-nomos.<epoch>.<random>/original` backups, links `~/.config/mise`, and runs `mise -E <host> bootstrap --save-env`. `mise` pours Homebrew bottles and casks directly, so no separate Homebrew installation is needed.

## Existing checkout

Run these commands on the target machine. On `amarna`, [restore the Tern archive](amarna-omarchy.md#step-4-bootstrap-nomos) before applying, then run the first apply from a terminal to authorize the machine in Tailscale.

```sh
./bootstrap --check
./bootstrap --dry-run
./bootstrap
```

The previews require `mise` 2026.12.0 or newer. `--check` verifies `mise`, `git` (and Xcode Command Line Tools on macOS), the host entry, and a resource plan without asking for a sudo password. `--dry-run` previews backups and the broader bootstrap, including dotfiles and tools. Neither links the checkout, moves backups, nor saves a host.

On apply, `./bootstrap` installs a missing `mise` into `~/.local/bin/mise` via `https://mise.run`, checks `min_version` (upgrading on macOS if older, or stopping with an `omarchy update` reminder on Linux), and installs Xcode Command Line Tools on macOS if missing. It uses the Mac's local host name or the short Linux hostname. Pass `--host <name>` to select a different [host set](../.config/mise/miserc.toml).

The script links `~/.config/mise` to `<repo>/.config/mise`, trusts the checkout's configs, moves any real files or directories blocking managed symlinks into `*.pre-nomos.<epoch>.<random>/original` backups, and runs `mise -E <host> bootstrap --save-env`. Mise saves `env` in the gitignored `.config/mise/miserc.local.toml` and keeps other local settings. Pass `--no-backup` to refuse existing conflicts instead of backing them up, or `--no-adopt` to run from the checkout without linking or saving a host.

## Fresh checkout with mise and git installed

When `mise` and `git` are already present and `~/.config/mise` is empty, `mise` can also [clone the repository and link its nested config directory](https://mise.jdx.dev/bootstrap/from-repository.html#global-config-elsewhere) directly:

```sh
mise -E amarna bootstrap --from https://github.com/solforged/nomos.git --from-dir ~/src/nomos --config-dir .config/mise --save-env
```

Run the apply from a terminal for Tailscale sign-in on `amarna`. For a full preview before applying, clone the repository yourself and use the existing-checkout workflow. With no checkout yet, `--from` with `--dry-run` only previews the clone.

## Local changes

After adoption, run `mise bootstrap --dry-run` or `mise bootstrap` from any directory. From the checkout, `switch` and `upgrade` use the saved host unless you select another environment with `-E` or `MISE_ENV`. A task's `--host` takes precedence for that run. Before adoption, select a host explicitly.

```sh
mise bootstrap plan
mise -E aster bootstrap plan --json
mise run switch --host amarna --dry-run
mise run switch
mise run upgrade --dry-run
```

These commands inspect or change the **local** machine. For a preview on another machine, use [remote deployment](fleet.md#remote-deploys-over-ssh). `upgrade` can fast-forward the linked checkout before applying. On Linux, it skips system packages. Use `omarchy update` for system upgrades and `mise run switch` to install missing packages.

### Adopt the Neovim config

Nomos links the entire `~/.config/nvim` directory. If it is still a real directory, close Neovim and move it to a sibling backup before running `mise dot apply ~/.config/nvim`. To retain plugin revisions and LazyExtras selections, copy `lazy-lock.json` and `lazyvim.json` from that backup into `~/.local/state/nvim/` before starting Neovim. Leave `~/.local/share/nvim/` in place.

On Omarchy, skip the Neovim setup and refresh commands: they reinstall Omarchy's theme configuration. In shells that inherited Nomos's old `VIMINIT` setting, run `unset VIMINIT` before starting Neovim.

## Rollback

- **Dotfiles:** `mise dot diff` shows drift; `mise dot status` lists managed links.
- **Unapplying a module:** `mise -E <module> bootstrap unapply --dry-run` previews removing a deselected module's resources.
- **Reverting a change:** `git revert` or `git checkout <rev>` and re-run `mise bootstrap`.
- **Removing global adoption:** remove the `~/.config/mise` symlink and only the `env` entry from `.config/mise/miserc.local.toml` if you want to forget the host.
