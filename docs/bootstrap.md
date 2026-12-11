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
├── hosts/                # Per-host overrides and host-owned files (hyperion, aster, sigil)
├── styles/               # Vale LLMTics prose style rules and fixtures
├── templates/            # Starter mise.toml manifests (python, node, rust)
├── tasks/                # File tasks with #USAGE specs
└── .config/mise/         # Adopted as ~/.config/mise (miserc.toml, config.toml, conf.d symlinks)
```

## First activation on a Mac

Preview changes first, then apply:

```sh
./bootstrap --dry-run
./bootstrap
```

`./bootstrap` performs four steps:

1. Verifies or installs `mise` into `~/.local/bin/mise` via `https://mise.run`.
2. Detects the host name via `scutil --get LocalHostName` (override with `--host`).
3. Links `~/.config/mise` to `<repo>/.config/mise` and writes the gitignored `.config/mise/miserc.local.toml` selecting `env = ["<host>"]`.
4. Trusts the repository configs and runs `mise -E <host> bootstrap`.

Use `--no-adopt` to run a dry run or plan without linking `~/.config/mise`.

## Rollback

- **Dotfiles:** `mise dot diff` shows drift; `mise dot status` lists managed links.
- **Unapplying a module:** `mise -E <module> bootstrap unapply --dry-run` previews removing a deselected module's resources.
- **Reverting a change:** `git revert` or `git checkout <rev>` and re-run `mise bootstrap`.
- **Removing global adoption:** remove the `~/.config/mise` symlink and delete `.config/mise/miserc.local.toml`.
