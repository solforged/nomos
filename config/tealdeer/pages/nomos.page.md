# nomos

> Declarative macOS fleet management tasks (`hyperion`, `aster`, `sigil`).
> More information: <https://github.com/solforged/nomos>.

- Preview the bootstrap plan for this host without applying changes:

`mise run plan`

- Apply fleet configuration locally:

`mise run switch`

- Run all linters (`hk`), Zsh/Node/Vale tests, and fleet bootstrap plans:

`mise run check`

- Upgrade `mise`, tools, Homebrew packages, and repos, then apply:

`mise run upgrade`

- Preview or apply changes to a remote host over SSH:

`mise run deploy --host {{sigil}} --dry-run`

- Preview removing an opt-in capability module (e.g., `rex`, `media`, `gaming`):

`mise -E {{module}} bootstrap unapply --dry-run`

- Check managed dotfile links and drift:

`mise dot status && mise dot diff`

- Sign outgoing commits and push (required for `sigil` pull verification):

`git sp`

- Inspect or force signed pull mode on `sigil`:

`sudo /usr/local/libexec/mise bootstrap pull status`
