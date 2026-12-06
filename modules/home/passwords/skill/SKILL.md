---
name: proton-pass
description: "Retrieves agent-scoped credentials from Proton Pass via pass-cli using the isolated agent session and mandatory PROTON_PASS_AGENT_REASON audit header."
---

# Proton Pass (`pass-cli`)

Always isolate agent commands from the user's personal `pass-cli` session:

```sh
export PROTON_PASS_SESSION_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/proton-pass-agent/session"
```

## Session check and recovery

Check `pass-cli info` before running commands. If unauthenticated or expired, re-authenticate using the PAT stored in macOS Login Keychain (never copy the token into files, git, or memory-wiki):

```sh
mkdir -p -m 700 "$PROTON_PASS_SESSION_DIR"
pass-cli logout --force 2>/dev/null || true
PROTON_PASS_PERSONAL_ACCESS_TOKEN="$(/usr/bin/security find-generic-password -s nomos-proton-pass-agent-pat -a agent -w)" pass-cli login
pass-cli info
```

## Reading and discovering items

Set `PROTON_PASS_AGENT_REASON` on every `item view`, `item create`, `item update`, `item trash`, `item untrash`, and `vault update` call:

```sh
pass-cli vault list --output json
pass-cli share list --output json
pass-cli item list --vault-name "Agents" --output json
PROTON_PASS_AGENT_REASON="Why this credential is needed" pass-cli item view \
  --vault-name "Agents" --item-title "<Title>" --field password
```

Fetch only the field you need (`--field` or `pass://SHARE_ID/ITEM_ID`), use `pass-cli test` to check API health, and never echo retrieved secrets into logs, commits, or notes.
