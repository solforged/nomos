# ovnfs

> Copy-on-write isolated checkouts of any directory (includes uncommitted and ignored files).
> More information: <https://github.com/stencil-hq/ovnfs>.

- Open a new checkout of the current directory and capture its path:

`P=$(ovnfs new --name {{repo-task}}) && cd "$P"`

- List active checkouts:

`ovnfs ls`

- Inspect changes made inside a checkout (`--stat` for summary, `-p` for patch):

`ovnfs diff {{name}} -p`

- Apply uncommitted edits from a checkout back into the source directory:

`ovnfs apply {{name}} --dry-run`

- Land Git commits from a checkout onto the source branch:

`ovnfs land {{name}}`

- Pull newer files from the source directory into a checkout to resolve conflicts:

`ovnfs pull {{name}}`

- Remove a checkout after landing or discarding its changes:

`ovnfs rm {{name}}`

- Run a command inside a disposable checkout of a specific Git revision:

`ovnfs run --rev {{HEAD}} -- {{command}}`
