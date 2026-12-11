# pitchfork

> Local development daemon supervisor.
> More information: <https://pitchfork.jdx.dev>.

- List all daemons and their current status:

`pitchfork list`

- Start a daemon defined in `pitchfork.toml`:

`pitchfork start {{daemon}}`

- Stop or restart a running daemon:

`pitchfork restart {{daemon}}`

- Tail logs for a daemon:

`pitchfork logs {{daemon}}`

- Inspect detailed status of a daemon:

`pitchfork status {{daemon}}`

- Open the interactive daemon dashboard:

`pitchfork tui`

- Remove stopped or failed daemons from the list:

`pitchfork clean`
