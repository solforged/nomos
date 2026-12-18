# nomos

Declarative macOS and Linux fleet configuration built on [mise](https://mise.jdx.dev/), [hk](https://hk.jdx.dev/), and [fnox](https://fnox.jdx.dev/) for `hyperion`, `aster`, `sigil`, and `amarna`.

## Bootstrap and apply

On a fresh macOS or Linux host (even before Xcode Command Line Tools, Git, or `mise` are installed):

```sh
curl -fsSL https://raw.githubusercontent.com/solforged/nomos/main/bootstrap | sh
curl -fsSL https://raw.githubusercontent.com/solforged/nomos/main/bootstrap | sh -s -- --host hyperion
```

Or run from an existing checkout on the target host. On `amarna`, [restore the local Tern tarball](docs/amarna-omarchy.md#step-4-bootstrap-nomos) before applying.

```sh
./bootstrap --check            # Verify mise, git, host entry, and bootstrap plan
./bootstrap --dry-run          # Preview backups and changes without modifying the host
./bootstrap                    # Install mise/CLT if needed, back up conflicts, adopt, and apply
./bootstrap --host hyperion    # Override hostname detection
```

After bootstrap, run `mise bootstrap --dry-run` or `mise bootstrap` from any directory.

## Development

```sh
mise run check                        # Run hk linters, Zsh/Node/Vale tests, and fleet plans
mise run fmt                          # Format TOML, Markdown, and shell scripts via hk
mise run plan                         # Show the bootstrap plan for this host
mise run switch                       # Apply locally, installing missing packages
mise run upgrade                      # Upgrade tools, update repos, and apply
mise run deploy --host aster -n       # Upload the working tree and preview over SSH
```

On Linux, use `omarchy update` for the OS and system `mise`. `mise run upgrade`, `switch --update`, and `switch --upgrade` skip Linux packages to avoid partial Arch upgrades. On macOS, `mise run upgrade` also self-updates `mise` and upgrades Homebrew packages. `--update` (included in `upgrade`) can fast-forward the Nomos checkout linked from `~/.config/mise` before applying.

Prefer [signed pull](docs/fleet.md#signed-pull-mode-on-sigil) on `sigil`.

## Guides

- [Bootstrap, adoption, and rollback](docs/bootstrap.md)
- [Fleet deploys, signed pull mode, and fnox secrets](docs/fleet.md)
- [Deploying hardened Omarchy on amarna](docs/amarna-omarchy.md)
