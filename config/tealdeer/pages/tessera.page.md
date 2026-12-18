# tessera

> Personal knowledge wiki, tasks, work clock, and FSRS-6 spaced repetition CLI.

- Open the interactive hub in Tern:

`tessera open`

- Look up a concept by title or alias:

`tessera wiki lookup {{name}}`

- Full-text search across concepts (filter with `--type`, `--status`, `--limit`):

`tessera wiki search {{words}}`

- Display a concept's status, trust tier, and body:

`tessera wiki show {{id}}`

- View or replace current focus (`now.md`):

`tessera wiki now`

- Show newest activity log entries:

`tessera wiki recent`

- List pending wiki drafts and proposed triage items:

`tessera triage ls`

- Check links, schema conformance, and staleness:

`tessera wiki lint --strict`

- Run a Git sync or inspect sync status:

`tessera sync run && tessera sync status`
