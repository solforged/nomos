# nomos

> Declarative macOS (`hyperion`, `aster`, `sigil`) and Linux (`amarna`) fleet management.
> More information: <https://github.com/solforged/nomos>.

- Preview the bootstrap plan for this host without applying changes:

`mise bootstrap plan`

- Apply locally and install missing packages:

`mise run switch`

- Run all linters (`hk`), Zsh/Node/Vale tests, and fleet bootstrap plans:

`mise run check`

- Upgrade the OS and system `mise` on `amarna`:

`omarchy update`

- Upgrade tools and update repos (can fast-forward Nomos), upgrading packages and `mise` itself only on macOS:

`mise run upgrade`

- Upload the working tree subject to exclusions and preview over SSH (choose one of `--host`, `--tag`, `--all`):

`mise run deploy --host {{aster}} --dry-run`

- Preview updates across workstations including `amarna`, skipping Linux packages:

`mise run deploy --tag workstation --update --dry-run`

- Preview removing an opt-in capability module (e.g., `media`, `gaming`, `ovnfs`):

`mise -E {{module}} bootstrap unapply --dry-run`

- Check managed dotfile links and drift:

`mise dot status && mise dot diff`

- Sign outgoing commits and push (required for `sigil` pull verification):

`git sp`

- Inspect signed pull on `sigil` (preferred over SSH deploys):

`sudo /usr/local/libexec/mise bootstrap pull status`

- Retry signed pull after fixing host state (failed applies only restore the checkout):

`sudo /usr/local/libexec/mise bootstrap pull run --force`
