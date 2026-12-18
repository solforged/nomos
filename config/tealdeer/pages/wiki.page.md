# wiki

> Personal Tessera wiki CLI for lookup, capture, review, and background sync.

- Look up concepts by title, alias, or near name:

`wiki lookup {{name}}`

- Full-text search across concepts (filter with `--type`, `--tag`, `--stale`):

`wiki search {{words}}`

- Display a concept's status, trust tier, and body:

`wiki show {{id}}`

- View or replace current focus (`now.md`):

`wiki now`

- Show newest activity log entries:

`wiki recent`

- Interactively review and verify pending draft entries:

`wiki review`

- Check links, schema conformance, and staleness:

`wiki lint --strict`

- Run a Git sync or inspect consolidation status:

`wiki sync run && wiki dream status`
