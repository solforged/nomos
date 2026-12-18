---
name: auditing-omp-releases
description: Audit recent oh-my-pi (OMP) releases against nomos-managed OMP defaults, presets, extensions, and rules using source-backed evidence.
---

# Auditing OMP releases

Audit changes between `.omp/skills/auditing-omp-releases/reviewed-through` and the currently installed `omp` version against every OMP surface managed in `nomos`:

- `modules/ai/omp/mise.workstation.toml`
- `config/agents/omp/defaults.yml`
- `config/agents/omp/presets.yml`
- `config/agents/omp/*.ts` (extensions)
- `config/agents/omp/rules/` and `config/agents/omp/commands/`

Do not mutate managed files, live `~/.omp/` state, or `reviewed-through` during the audit unless the user asks for follow-up edits. Never print credentials, tokens, or OAuth state.

## Steps

1. **Establish the version window.** Read `reviewed-through` and run `omp --version`. Inspect upstream release notes or changelogs for versions strictly newer than `reviewed-through` up to the target version.
2. **Audit explicit keys.** Classify every key in `defaults.yml` and `presets.yml` as:
   - `intentional-override` (differs from upstream default for a documented reason),
   - `default-equal` (matches current upstream default or built-in role fallback; candidate for removal),
   - `migrated-legacy` (renamed or deprecated upstream), or
   - `unknown` (ignored or wrong type in the current schema).
3. **Audit extensions and hooks.** Check whether extension APIs used by `config/agents/omp/*.ts` changed signature, behavior, or built-in coverage (e.g., an upstream fix that makes a local guard obsolete).
4. **Scan for notable new features.** Flag only upstream features or default shifts that materially change safety, trust boundaries, model routing, or daily workflow.
5. **Report.** Summarize findings by classification with version citations and recommended next actions. Once any follow-up edits land, update `reviewed-through` to the audited version.
