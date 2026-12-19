# Fleet deploys, signed pull mode, and fnox secrets

## Checks, previews, and drift

Run these from the checkout. Choose the command based on what you want to inspect:

- `mise run check` validates the task definitions and root lock, runs linters and tests, and checks module selection and unprivileged plans for each profile. With the task tools installed, these checks work offline. Plans reflect the local OS, not the state of other machines.
- `mise doctor project` checks this machine's prerequisites, including checkout adoption, host selection, signing files, and integrations. Add `--json` for a report. Review the suggested fixes; `mise` does not run them.
- `mise run plan --json` previews planned resources. `mise run switch --dry-run` previews the broader local apply, including dotfiles and tools. `--host aster` changes the configuration, **not** the machine being inspected.
- `mise run drift` compares the active configuration with live local state. It runs both [`bootstrap status --missing`](https://mise.jdx.dev/cli/bootstrap/status.html) and [`bootstrap settings status --missing`](https://mise.jdx.dev/cli/bootstrap/settings/status.html), since the first omits settings such as Git and macOS power preferences. Both list their results even if the first finds drift. Differences, unavailable settings plugins, or command errors fail the task. `--json` prints two consecutive reports. Trusted dotfile templates can execute commands during inspection.

### Refresh the root task lock

After changing task tools, refresh `mise.lock` from the repository root and review the diff. This is the task toolchain, not a lock for each host's global tools.

```sh
mise lock --platform linux-x64,macos-arm64
mise lock --check
```

[`mise lock`](https://mise.jdx.dev/cli/lock.html) keeps matching versions. Add `--bump` to update floating requests or `--dry-run` to preview. Both may download artifacts. `--check` works offline and writes nothing.

### Opt-in network checks

Neither of these runs during `mise run check`:

- `mise run drift-remote aster` runs [`mise bootstrap remote status --json`](https://mise.jdx.dev/cli/bootstrap/remote/status.html). Use positional host names, `--tag workstation`, or `--all`. **No selector means every inventory host**, including `sigil`. As with a [remote dry run](#remote-deploys-over-ssh), review exclusions first: status uploads the working tree and stages `mise` over SSH. It reports the last apply and pending plan changes, not dotfile or tool drift. Privileged resources can show as unknown without passwordless sudo. Unreachable hosts, failed checks, and pending changes fail the task unless you pass `--no-fail`.
- `mise run audit` runs [`mise audit`](https://mise.jdx.dev/cli/audit.html) against OSV.dev for configured tool versions. Pass tool names to narrow the query, `--no-global` to exclude global-only tools, or `--json` to list findings and unchecked versions separately. Findings return status 1. The task does not upgrade anything.

## Remote deploys over SSH

Choose exactly one selector from the [inventory](../mise.toml): `--host` (`hyperion`, `aster`, `sigil`, `amarna`), `--tag` (`macos`, `linux`, `workstation`, `headless`), or `--all`. Prefer signed pull for `sigil`: `--all` includes it and SSH deploys bypass pull verification.

```sh
mise run deploy --host aster --dry-run
mise run deploy --host aster
mise run deploy --tag workstation --update --dry-run
mise run deploy --all --dry-run
```

Even a [remote dry run](https://mise.jdx.dev/bootstrap/remote.html#first-run) connects over SSH, uploads the working tree, stages `mise`, and inspects the host with its `mise_env`. Review the archive exclusions before sending: uncommitted edits, untracked files, and Git-ignored files can all travel unless excluded. Keep secrets outside the source tree.

`workstation` includes `amarna` alongside `hyperion` and `aster`. `deploy --update` skips the Linux package phase even for mixed selections such as `--tag workstation` and `--all`. On `amarna`, use `omarchy update` for the OS and system `mise`, then plain `mise run switch` for missing packages. [Restore Tern](amarna-omarchy.md#step-4-bootstrap-nomos) before the first apply.

### SSH and Tern access boundary

Tailscale SSH stays disabled (`--ssh=false`). OpenSSH reads only the root-owned `/etc/nomos/tailnet-ssh-authorized-keys` deployed from `hosts/<host>/authorized_keys`, with forwarding disabled on both macOS and Linux.

- Workstations (`hyperion`, `aster`, `amarna`) share fleet SSH host aliases in `modules/shell/ssh/mise.workstation.toml` and authorize each other plus both `yubikey-*-signing` keys as break-glass recovery.
- `sigil` authorizes all three workstations plus both YubiKeys and stays leaf-only with no outbound fleet SSH aliases or keys.
- Tern remote sessions (`UDP 8376`, plus the configured relay) read `~/.ssh/authorized_keys` directly, separate from OpenSSH. Keep phone pairing (such as `neos`) on Tern rather than opening TCP 22 to phones; on a new host run `tern remote setup <host>` (or `tern remote install --user --at-boot` on headless Macs) followed by `tern remote pair`.

## Signed pull mode on `sigil`

On `sigil`, a root `LaunchDaemon` (`/Library/LaunchDaemons/dev.mise.bootstrap-pull.plist`) fetches the pinned Git ref on a schedule and runs `mise bootstrap` acting for `admin`. [Pull mode](https://mise.jdx.dev/bootstrap/pull.html) requires a fast-forward and verifies the SSH signature of only the commit it applies, not every intervening commit. The signer vouches for the whole tree.

Print the exact setup commands (or add `--apply` directly on `sigil`):

```sh
mise run pull-setup --env sigil --repo https://github.com/solforged/nomos.git
```

`mise run pull-setup --apply` installs the root-owned binary at `/usr/local/libexec/mise`. `--self-update` checks for eligible releases on apply and, by default, daily when the commit is unchanged.

### Recovery

After a failed apply, `mise` restores the last good checkout, **not host state**. Inspect `status` and `/var/db/mise/bootstrap-pull/pull.log` for partial changes. After fixing a host issue, use `--force` to retry immediately or reapply an unchanged commit. It still verifies the commit.

```sh
sudo /usr/local/libexec/mise bootstrap pull status
sudo /usr/local/libexec/mise bootstrap pull run --force
```

For a bad configuration, push a new signed fix or revert. Pull refuses a rewind past the last good commit. Repair any remaining host changes separately.

### Signing workflow

Local commits stay unsigned so editors and sandboxed agents can commit without touching SSH keys. Before pushing commits to `nomos` (which `sigil` verifies before applying):

```sh
git sign
git push
```

`git sign` signs outgoing commits with `user.signingkey` (currently `~/.ssh/id_ed25519_github.pub`, migrating per workstation to an uncached `~/.ssh/signing/id_ed25519.pub` whose passphrase lives in 1Password rather than the OS keyring). When the key is not loaded in `SSH_AUTH_SOCK`, `nomos-git-sign` unlocks it once in a short-lived `ssh-agent` and exits it when done; keeping it in `~/.ssh/signing/` also keeps it out of `gcr-ssh-agent` preloading on Linux. The global `pre-push` hook runs `gitleaks` across every repository and requires a trusted (`G`) signature on `nomos` (or any repository with `git config nomos.requireSignedPush true`).

Git and Jujutsu use [config/git/allowed_signers](../config/git/allowed_signers). Pull pins a root-owned copy by SHA-256 at installation. Pushing edits cannot rotate that pin. Before switching keys, verify the new signer file independently on `sigil` and reinstall the pin from the reviewed checkout:

```sh
sudo /usr/local/libexec/mise bootstrap pull install --allowed-signers config/git/allowed_signers
```

## Secrets with `fnox`

Fleet secrets split into two layers:

- [fnox.toml](../fnox.toml) in this repository defines the `age` provider with your primary and backup YubiKey PIV recipients (`~/.config/fnox/age.txt` by default, override with `FNOX_AGE_KEY_FILE`) for shared infrastructure templates and deploys.
- `~/.config/fnox/config.toml` stays local and untracked for personal API keys (Tailscale, Cloudflare, read-only GitHub tokens), encrypted to each Mac's Secure Enclave with `age-plugin-se` so decryption requires Touch ID or your login password.

`modules/security/secrets` installs `fnox`, `age`, and `age-plugin-se` (on macOS) and merges `[audit]` and `[mcp]` defaults from [config/fnox/config.toml](../config/fnox/config.toml) into `~/.config/fnox/config.toml` without touching local providers or secrets.

### Initializing a Mac's Secure Enclave key

Generate a hardware-bound identity on a new Mac (for example `aster`):

```sh
age-plugin-se keygen -o ~/.config/fnox/age-se.txt --access-control=any-biometry-or-passcode
chmod 600 ~/.config/fnox/age-se.txt
```

Add the printed `age1se1...` recipient under `[providers.age-se.recipients]` in `~/.config/fnox/config.toml` (optionally alongside a backup `age1yubikey1...` recipient for recovery), then re-encrypt from an existing Mac with `fnox reencrypt -p age-se -g`.

### Storing and using secrets

```sh
# Store a personal API key in ~/.config/fnox/config.toml
fnox set CLOUDFLARE_API_TOKEN --provider age-se -g

# Inspect secret access logs (names and commands only, never values)
fnox audit

# Inject secrets into a bootstrap run (for [bootstrap.secrets] templates)
fnox exec -- mise bootstrap
```

`fnox exec` alone never forwards secrets over SSH. Supply them on the host or explicitly enable each named `[bootstrap.secrets]` input under [`[bootstrap.remote.forward]`](https://mise.jdx.dev/bootstrap/secrets.html#forward-a-secret-from-this-machine). The fleet inventory enables none. Forwarded values reach every selected host on apply, not on dry runs.

### Coding agent brokering (`fnox mcp` and `fnox proxy`)

The managed `[mcp]` table restricts `fnox mcp` to `exec` and `request_secret`, omitting `get_secret`. Agents can run commands with secrets injected (stdout and stderr scrubbed to `[REDACTED]`) or open a local one-time `127.0.0.1` form when a key is missing, while never reading raw values.

`agy`, `codex`, `hermes-agent`, `omp`, and `pi` register the `fnox` MCP server automatically via `[dotfiles]`. For Claude Code, register it once with its CLI so `mise` stays out of Claude's runtime `~/.claude.json`:

```sh
claude mcp add -s user fnox -- fnox mcp
```

For strict per-domain and per-path isolation (where even the child process only receives placeholder environment variables and `fnox` injects real headers on matching HTTPS endpoints), add `[[proxy.rules]]` entries to `~/.config/fnox/config.toml` and launch commands with `fnox proxy run --sandbox -- <cmd>`. Under `fnox proxy run`, `fnox mcp` relays placeholders as well.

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

## Swapping terminals (`herdr`, `rex`, `tern`, `linux-tern`, `ghostty`)

`herdr`, `rex`, `tern`, `linux-tern`, and `ghostty` are independent capability modules in `modules/apps/`. Toggle them on any host in [.config/mise/miserc.toml](../.config/mise/miserc.toml) and run `mise run switch` (or preview removing one with `mise -E <name> bootstrap unapply --dry-run`).

- **`herdr`**: installs `Herdr.app`, `hc`, and Herdr settings. Pair with **`terminal-browser`** for the `terminal-browser` app, agent skills, and Herdr terminal-socket LaunchAgent.
- **`rex`**: opt-in (`"rex"`), installs `Rex.app`, exposes the Rex Server CLI on `PATH`, and links `~/.config/rex/init.lua`.
- **`tern`** (macOS): merges font/theme defaults into `~/Library/Application Support/Tern/settings.json` and exposes `/Applications/Tern.app/Contents/MacOS` on `PATH`. Because `Tern.app` is invite-only, install it once into `/Applications/Tern.app` and let it self-update. Pair with `"ovnfs"` to install `ovnfs` and enable Claude/Codex worktree hooks.
- **Both Tern modules** configure `orrery-dark` and `orrery-light` (linked by `modules/apps/solforge-theme` alongside `solforge-dark` and `solforge-light`) and deploy the `nomos-nvim` plugin, which opens files from the Files pane, Open file…, file links, and drops in the Neovim of the focused tab. Run `tern plugin reload` after the first apply. In Tern, Neovim takes its interface colors from the Tern theme. Tern's Files pane, toasts, Notification Center, and progress bar replace neo-tree, the notifier, and noice's LSP progress (`<leader>e`, `<leader>fe`, `<leader>n`). See [config/nvim/lua/config/tern.lua](../config/nvim/lua/config/tern.lua).
- **`linux-tern`** (Linux): installs the invite-only Linux tarball staged in `~/.local/share/nomos/archives/Tern-<version>-linux-x86_64.tar.gz` through `mise`'s `http:` backend (SHA-256 verified, with `postinstall` running `tern register`), merges shared defaults plus `auto_update: false` and `desktop_integration: false` into `~/.config/tern/settings.json`, and sets `so.stencil.tern.desktop` first in `~/.config/xdg-terminals.list` with Ghostty and Foot as fallbacks. To upgrade before a public release ships, stage the new tarball in `~/.local/share/nomos/archives/`, bump `version` and `checksum` in [modules/apps/tern/mise.linux-tern.toml](../modules/apps/tern/mise.linux-tern.toml), and run `mise run switch`.

## Themes

`modules/apps/solforge-theme` clones [solforged/solforge-theme](https://github.com/solforged/solforge-theme) via `[bootstrap.repos]` into `~/.local/share/nomos/solforge-theme` and links `orrery-dark`, `orrery-light`, `solforge-dark`, and `solforge-light` into Neovim (`~/.local/share/nvim/site/colors/`), Tern, Omarchy (on Linux), and `omp` via `nomos-theme-link`, retiring legacy GitHub theme links. Run `nomos-theme-link --check` to inspect the links without changing anything.

## Tessera

`modules/apps/tessera` installs the `tessera` binary (`github:solforged/tessera`, major `4`), clones `solforged/tessera` via `[bootstrap.repos]` into `~/.local/share/nomos/tessera`, installs agent hooks and helper scripts, installs `gocryptfs` on Linux workstations for encrypted private areas, and configures the periodic sync schedule (`launchd` on macOS, `systemd --user` on Linux, every 10m). Overnight dreaming is intentionally not scheduled by nomos: install it on the hub host only, once a dream model is configured and authorized, with `tessera dream schedule install --role standalone` (it writes and enables `tessera-dream.timer`). Older bootstraps created legacy `memory-wiki-sync` and `memory-wiki-dream` systemd units or launchd agents; disable and remove those when encountered.

The final bootstrap hook links the `tessera`, `park`, and `wiki-sync` skills, the `omp` extension, the Tern plugin, and the Hermes Agent memory provider for installed clients, retires older `memory-wiki` links, and moves an unmigrated `~/.local/share/memory-wiki` checkout to `~/.local/share/tessera`. Run `nomos-tessera-link --check` to inspect the links without changing anything. Rerun `nomos-tessera-link` after installing a client or moving a conflicting entry aside. For sync recovery, remote changes (such as moving to Forgejo), and release steps, see `docs/operations.md` in [solforged/tessera](https://github.com/solforged/tessera/blob/main/docs/operations.md).

## Hermes Agent

`modules/ai/hermes-agent` is an opt-in capability (`"hermes-agent"` in `.config/mise/miserc.toml`, enabled on `hyperion`). It merges `fnox` MCP, `auth.adopt_external_logins: false`, `memory.provider: tessera` (with the built-in `MEMORY.md`/`USER.md` stores off), and `skills.external_dirs` into `~/.hermes/config.yaml`, links `config/agents/AGENTS.md` to `~/.hermes/SOUL.md`, deploys shared skills to `~/.local/share/nomos/hermes-skills`, and registers a `dev.mise.hermes-gateway` LaunchAgent. Because Hermes v1.0+ user plugins are opt-in, run `hermes plugins enable tessera` once per host after linking.

Because Hermes bundles its own pinned Python 3.14 and `uv` runtime, install the app once after bootstrap:

```sh
nomos-hermes-install
hermes setup
```

On Apple Silicon macOS, `nomos-hermes-install` downloads and verifies the signed `Hermes Agent.app` bundle from `hermes-assets.nousresearch.com`, installs it into `/Applications/Hermes Agent.app`, and links its bundled CLI into `~/.local/bin`. Upgrades then happen in-app. On headless hosts such as `sigil`, pass `--cli-only` to run the upstream CLI installer with `--non-interactive --no-gateway-service` (pruning stray `~/.zshrc` or `~/.zprofile` stubs outside `ZDOTDIR`) and upgrade via `hermes update`.
