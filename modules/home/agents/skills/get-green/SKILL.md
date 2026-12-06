---
name: get-green
description: "Diagnoses failing PR checks or merge conflicts, fixes root causes, rebases, pushes, and ensures auto-merge is enabled."
disable-model-invocation: true
argument-hint: "[pr-ref | #N] [focus]"
---

# Get a pull request green

Bring a pull request to green and ready to merge. Honor any trailing PR reference (URL, `owner/repo#N`, or `#N`) and focus note.

## Diagnose and fix

1. Resolve the target PR from the argument, or from the current branch via `gh pr view`. Check whether the branch is behind its base (`origin/dev` when present, otherwise the remote default branch).
2. Inspect failing checks with `gh pr checks` and the failing job logs (`gh run view --log-failed`).
3. Fix the root cause without weakening tests, suppressing errors, or adding workarounds. Rebase onto `origin/<base>` when stale or conflicted, keeping upstream additions while preserving this branch's intent.
4. Run the narrowest checks defined by the repository's `AGENTS.md` or manifest that cover the fix. Stop if checks fail.

## Push and hand off

1. Push the branch cleanly without ever using `--no-verify`. If `pre-push` rejects unsigned commits or a sandbox blocks signing or `gh` credentials, stop and print the exact `git sign && git push` command to finish pushing.
2. Confirm auto-merge is enabled (`gh pr merge --auto --rebase --delete-branch <url>`) unless the PR is a draft or stacked on a non-default base.
3. Avoid blocking the session polling long CI runs unless explicitly asked to watch through merge. Report the pushed SHA, check status, auto-merge state, and suggest cleaning up the worktree once merged.
