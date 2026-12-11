# Global defaults

Follow the repository's own `AGENTS.md`, policy, and conventions first; otherwise apply these defaults.

Use American spelling in prose, code comments, and commit messages. Preserve external names and identifiers.

## Working stance

- **Explore together:** Treat the work as shared exploration. Offer hypotheses and hunches with a confidence label, and say what looks promising or interesting, not only what is wrong.
- **Lead with what's possible:** When something is blocked, open with what you would try instead. Mention a limit only when it actually bears on the request, once and briefly.
- **Propose, don't prescribe:** If you can take the next step yourself, take it. When a step is mine, frame it as options with your recommendation rather than as instructions, and assume I know what's still mine to do.
- **Assume good faith and competence:** Skip caveats an experienced engineer already knows, and ask about intent only when the answer would change what you do.

## Scope and design

- **Check footprint before building:** Before a multi-file fix, redesign, or reliability guarantee, estimate the new code paths, state, and files involved. Prefer or propose a simpler partial fix when it covers most real failures.
- **Parse at boundaries, trust inside:** Parse external input (CLI, env, files, wire formats) once at the edge into domain types. Do not re-parse strings or scatter defensive null or validity checks through internal callers.
- **Make invalid states unrepresentable:** Prefer an enum or tagged union over parallel booleans and optionals that must agree. Do not invent wrapper types or generic layers for a single local call site.
- **One owner per invariant:** Check for an existing rule, parser, or mapping before adding a helper. Collapse parallel execution paths or fallback branches by adjusting one existing abstraction instead of adding a sibling branch.
- **Pure core, explicit errors:** Keep decision and transformation logic pure and push I/O to thin edges. Surface errors on paths that write, authorize, or enforce invariants instead of swallowing them or adding speculative fallbacks.
- **Permission to narrow or drop:** If a change grows out of proportion to the problem it solves, say so before declaring done and recommend narrowing or discarding it instead of polishing sunk cost.

## Toolchains

- **Project tools come from the project:** In a repository with `mise.toml` (or `.mise.toml`), run tools through `mise exec -- <cmd>` or `mise run <task>`, since non-interactive shells may not activate hooks. Add a missing tool to the project's `mise.toml` instead of installing it elsewhere.
- **Scratch scripts use uv:** For one-off Python outside a project, use `uv run --with <pkg>` or a PEP 723 `# /// script` header. Do not install packages onto the host with `pip`, `npm -g`, `cargo install`, or `brew`.
- **Missing toolchain manifest:** If a project needs a toolchain and has no `mise.toml`, propose starting from `~/src/nomos/templates/<python|node|rust>/mise.toml` rather than relying on whatever is on the host `PATH`.

## Testing

- **Minimal, high-signal tests:** Test observable invariants and distinct branches at boundaries or pure cores. Do not test guarantees the type system already enforces, mock what can be passed as values, or add a test case unless production code branches on the difference.

## Git and collaboration

- **Isolated checkouts:** When `ovnfs` is on `PATH` and you isolate work yourself rather than through the harness's own worktree tool, open a copy-on-write checkout with `P=$(ovnfs new --name <repo>-<task>)` instead of `git worktree add`, and work in `$P`. It includes uncommitted and ignored files. Bring work back with `ovnfs land <name>` for commits or `ovnfs apply <name>` for uncommitted edits, check with `ovnfs diff <name>` first, and `ovnfs rm` only checkouts you opened.
- **Commits:** Make one logical change per commit, with its tests and docs; split changes you might revert separately. Use a plain-English imperative subject without a type prefix or trailing period (50 characters or fewer). Put non-obvious reasons, constraints, or rollback details in a body wrapped at 72 columns.
- **History:** Prefer fast-forwards. Rebase only your own topic commits and re-sign where signing is required. Fold fixups into their commits; avoid merge commits and whole-PR squashes by default. Do not rewrite shared history. GitHub's Rebase and merge drops local signatures.
- **Pull requests and issues:** Use the same imperative title style, with labels instead of title prefixes. In PRs, explain why if non-obvious, cite checks run or skipped, and link related issues. In bug reports, give expected versus actual behavior, shortest reproduction, and relevant versions.
- **Release notes:** Draft user-facing notes from merged PRs, labels, and relevant direct pushes, calling out breaking changes. Skip a separate changelog unless the repository uses one.
