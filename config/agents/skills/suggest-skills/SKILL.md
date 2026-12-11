---
name: suggest-skills
description: "Mines recent Antigravity, Claude Code, Codex, and omp sessions for repeated requests and rituals, then proposes shared skills or scripts."
disable-model-invocation: true
---

# Suggest skills

Window: days given as the argument, default `7`.

## Steps

1. Run `node ./scripts/digest.mjs <days>` (resolving `./scripts/digest.mjs` relative to this skill's directory). It prints deduplicated user prompts (`date harness project [xN] text`) and the top shell commands. Antigravity contributes prompts only.

2. Inventory what exists: `~/.gemini/antigravity-cli/skills/`, `~/.claude/skills/`, `~/.codex/skills/`, `~/.omp/agent/skills/`, and the current repository's `.agents/skills/` directory. Never propose a duplicate; if an existing skill is invoked and then corrected, propose an edit to it instead.

3. Keep patterns seen at least twice, preferring ones across sessions or days: repeated requests, multi-step rituals, recurring corrections, repeated command sequences.

4. Map each to the lightest form:

   | Pattern | Form |
   | --- | --- |
   | The user retypes the same request | Slash-only skill (`disable-model-invocation: true`) |
   | The agent should act without being asked | Model-invoked skill whose description says "Use when ..." |
   | A deterministic command sequence | A script in a skill's `scripts/` or a `mise` task |
   | A recurring style or policy correction | One bullet in `AGENTS.md` |
   | Only one repository needs it | That repository's own `.agents/skills/` directory |

5. Reply with one table and nothing else: `#`, pattern, evidence (count, harnesses, a quoted prompt fragment), form, proposed name. Use at most 8 rows, ranked by frequency times steps saved. Wait for a pick.

6. For each picked skill, add `config/agents/skills/<name>/SKILL.md` in `~/src/nomos`, wire it in the relevant `modules/ai/*/mise.*.toml` files, match the frontmatter and numbered-step style of its neighbors in under 40 lines, verify with `mise run check`, and apply with `mise run switch`.
