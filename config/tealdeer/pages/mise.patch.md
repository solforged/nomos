- Run a project task defined in `mise.toml` or `tasks/`:

`mise run {{task}}`

- Run a command using the project's declared tool versions:

`mise exec -- {{command}}`

- Preview or apply fleet bootstrap changes locally:

`mise bootstrap --dry-run`

- Preview removing a single capability module:

`mise -E {{module}} bootstrap unapply --dry-run`

- Check managed dotfile links and local drift:

`mise dot status && mise dot diff`
