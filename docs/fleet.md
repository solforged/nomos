# Fleet deploys, signed pull mode, and fnox secrets

## Remote deploys over SSH

Host inventory is declared under `[bootstrap.remote.hosts]` in [mise.toml](../mise.toml). Preview or apply changes to any host or tag from a workstation:

```sh
mise run deploy --host sigil --dry-run
mise run deploy --host sigil
mise run deploy --tag workstation --dry-run
mise run deploy --all --dry-run
```

`mise bootstrap remote` packages this checkout (excluding local overrides and `.git`), stages `mise` on the remote Mac, and runs `mise bootstrap` with that host's `mise_env`.

## Signed pull mode on `sigil`

For an unattended Mac Studio, `mise bootstrap pull` runs a root `LaunchDaemon` (`/Library/LaunchDaemons/dev.mise.bootstrap-pull.plist`) that fetches the pinned Git repository on a schedule, verifies that each new commit is SSH-signed by a key in [config/git/allowed_signers](../config/git/allowed_signers), fast-forwards, and applies `mise bootstrap` acting for user `admin`. Failed applies roll back to the last good commit.

Print the exact setup commands (or add `--apply` directly on `sigil`):

```sh
mise run pull-setup --env sigil --repo https://github.com/solforged/nomos.git
```

Because the root service executes `mise`, the binary must live in a root-owned directory such as `/usr/local/libexec/mise` (handled by `mise run pull-setup`). `--self-update` keeps that binary current on a 24-hour release cooldown.

Inspect or force a run on `sigil`:

```sh
sudo /usr/local/libexec/mise bootstrap pull status
sudo /usr/local/libexec/mise bootstrap pull run --force
```

### Signing workflow

Local commits stay unsigned for speed. Before pushing commits that `sigil` will pull:

```sh
git sign
git push
```

The `pre-push` hook blocks unsigned commits and runs `gitleaks` across outgoing commits. `config/git/allowed_signers` is the single owner for Git verification, Jujutsu verification, and `mise bootstrap pull`.

## Secrets with `fnox`

[fnox.toml](../fnox.toml) uses the pure-`age` provider encrypted to your primary and backup YubiKey PIV recipients. `fnox` looks for your age/YubiKey identity file at `~/.config/fnox/age.txt` by default (override with `FNOX_AGE_KEY_FILE`).

### Storing and using secrets

```sh
# Store a new secret encrypted in fnox.toml
fnox set EXAMPLE_TOKEN --provider age

# Inject secrets into a bootstrap run (for [bootstrap.secrets] templates)
fnox exec -- mise bootstrap

# Forward secrets to a remote deploy via [bootstrap.remote] forward = [...]
fnox exec -- mise run deploy --host sigil
```

### Adding a non-interactive host key (for `sigil`)

When `sigil` needs to decrypt secrets unattended during pull runs:

1. Generate a machine key on `sigil`:

   ```sh
   sudo mkdir -p /var/lib/fnox
   sudo age-keygen -pq=false -o /var/lib/fnox/age.txt
   sudo chmod 600 /var/lib/fnox/age.txt
   sudo age-keygen -y /var/lib/fnox/age.txt
   ```

   (`-pq=false` is required while sharing ciphertexts with classic `age1yubikey1...` recipients.)

2. Add `sigil = "age1..."` under `[providers.age.recipients]` in `fnox.toml`.

3. Re-encrypt with `fnox reencrypt -p age` and commit.

## Private Pi extensions (`pi-mono`)

On `hyperion`, `modules/ai/pi` installs `pi`, `AGENTS.md`, skills, and slash prompts while leaving private extensions in `~/src/pi-mono` decoupled from this public repository. After cloning `pi-mono`, link its extensions and opt-in tools with its own `mise` task:

```sh
mise -C ~/src/pi-mono run install -- --with predict --with herdr-title --with antigravity
```

## Swapping terminals (`herdr`, `rex`, `tern`)

`herdr`, `rex`, and `tern` are independent capability modules in `modules/apps/`. Toggle them on any host in [.config/mise/miserc.toml](../.config/mise/miserc.toml) and run `mise run switch` (or preview removing one with `mise -E <name> bootstrap unapply --dry-run`).

- **`herdr`**: installs `Herdr.app`, `hc`, `terminal-browser`, and the `terminal-browser` Herdr socket LaunchAgent.
- **`rex`**: opt-in (`"rex"`), installs `Rex.app`, exposes the Rex Server CLI on `PATH`, and links `~/.config/rex/init.lua`.
- **`tern`**: merges font/theme defaults into `~/Library/Application Support/Tern/settings.json` and exposes `/Applications/Tern.app/Contents/MacOS` on `PATH`. Because `Tern.app` is invite-only, install it once into `/Applications/Tern.app` and let it self-update. Pair with `"ovnfs"` to pin `ovnfs` and enable Claude/Codex worktree hooks.

## `memory-wiki`

`modules/apps/memory-wiki` clones `solforged/memory-wiki` via `[bootstrap.repos]` into `~/.local/share/nomos/memory-wiki`, installs `~/.local/bin/wiki` and agent hooks, registers the Obsidian vault on workstations, and configures `launchd` agents (sync every 10m; hourly leaf `dream` on workstations; overnight `03:15`/`05:00` consolidation on `sigil`). After the first bootstrap clones the repo, link its skills, `omp` extension, and Tern plugin once:

```sh
nomos-wiki-link
```
