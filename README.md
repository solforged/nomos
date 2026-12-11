# nomos

Declarative macOS and Linux fleet configuration built on [mise](https://mise.jdx.dev/), [hk](https://hk.jdx.dev/), and [fnox](https://fnox.jdx.dev/) for `hyperion`, `aster`, `sigil`, and `amarna`.

## Bootstrap and apply

From a checkout on the target Mac:

```sh
./bootstrap --check            # Verify mise, host entry, and bootstrap plan
./bootstrap --dry-run          # Preview changes without modifying the host
./bootstrap                    # Install mise if needed, adopt .config/mise, and apply
./bootstrap --host hyperion    # Override hostname detection
```

After bootstrap, run `mise bootstrap --dry-run` or `mise bootstrap` from any directory.

## Development

```sh
mise run check                 # Run hk linters, Zsh tests, and host bootstrap plans
mise run fmt                   # Format TOML, Markdown, and shell scripts via hk
mise run plan                  # Show the bootstrap plan for this host
mise run switch                # Apply locally
mise run upgrade               # Self-update mise, upgrade tools/packages, update repos, and apply
mise run deploy --host sigil   # Apply to a remote host over SSH
```

## Guides

- [Bootstrap, adoption, and rollback](docs/bootstrap.md)
- [Fleet deploys, signed pull mode, and fnox secrets](docs/fleet.md)
- [Deploying hardened Omarchy on amarna](docs/amarna-omarchy.md)
