# Migrating from Nix and Home Manager

Step-by-step runbook for cutting over a Mac currently managed by `nix-darwin`, Home Manager, and Determinate Nix.

## Before you start

Keep a second terminal window open during the cutover so you always have a working shell if an intermediate step changes `PATH` or your login shell.

1. **Preserve `Tern.app` (workstations using `tern`):** Home Manager copies the invite-only bundle into `~/Applications/Home Manager Apps/Tern.app`. Copy it into `/Applications/Tern.app` so it survives uninstalling Nix and can self-update:

   ```sh
   cp -R "$HOME/Applications/Home Manager Apps/Tern.app" /Applications/Tern.app
   ```

2. **Copy your YubiKey age identity stub:** `fnox` reads `~/.config/fnox/age.txt` by default. Copy an existing `~/.config/sops/age/keys.txt` stub so `fnox` decrypts secrets without re-enrolling keys:

   ```sh
   mkdir -p ~/.config/fnox
   cp ~/.config/sops/age/keys.txt ~/.config/fnox/age.txt
   chmod 600 ~/.config/fnox/age.txt
   ```

3. **Move aside any existing `~/.config/mise`:** if `~/.config/mise` exists and is non-empty, back it up so `./bootstrap` can link `~/.config/mise` to `.config/mise`:

   ```sh
   [ -e ~/.config/mise ] && mv ~/.config/mise ~/.config/mise.bak
   ```

4. **Note on `/Applications` apps:** `[bootstrap.brew] adopt = true` adopts existing apps in `/Applications` in place so macOS privacy permissions (TCC) stay intact.

## Step 1: Switch your login shell first

`nix-darwin` sets `UserShell` to `/run/current-system/sw/bin/zsh`. Switch to stock macOS `/bin/zsh` before uninstalling `nix-darwin`, or new terminals will fail to open once `/run/current-system` is gone:

```sh
chsh -s /bin/zsh
```

`modules/shell/zsh/mise.toml` also sets `login_shell = "/bin/zsh"` to keep it pinned.

## Step 2: Unload colliding LaunchAgents and LaunchDaemons

Home Manager and `nix-darwin` register jobs that bind the same socket or port as `mise`'s replacements (`dev.mise.*`). Unload them before bootstrapping:

```sh
uid="$(id -u)"
for label in \
    org.nix-community.home.terminal-browser-herdr-bridge \
    org.nix-community.home.memory-wiki-sync \
    org.nix-community.home.memory-wiki-dream \
    org.nix-community.home.ssh-agent; do
    plist="$HOME/Library/LaunchAgents/${label}.plist"
    if [ -f "$plist" ]; then
        launchctl bootout "gui/$uid" "$plist" 2>/dev/null || \
            launchctl bootout "user/$uid" "$plist" 2>/dev/null || true
        rm -f "$plist"
    fi
done
```

On `hyperion` (where `tailnet-sshd` binds `127.0.0.1:22022`), unload the `nix-darwin` daemon too:

```sh
if [ -f /Library/LaunchDaemons/org.nixos.tailnet-sshd.plist ]; then
    sudo launchctl bootout system /Library/LaunchDaemons/org.nixos.tailnet-sshd.plist 2>/dev/null || true
fi
```

## Step 3: Remove `nix-darwin` and Home Manager symlinks

1. Uninstall `nix-darwin` so `/etc/static`, `/etc/pam.d/sudo_local` (which is a symlink that `mise` refuses to overwrite), `/etc/zshenv` Nix hooks, and `org.nixos.*` LaunchDaemons are removed cleanly:

   ```sh
   sudo /run/current-system/sw/bin/darwin-uninstaller
   ```

   If `/etc/pam.d/sudo_local` still remains as a symlink, remove it (`sudo rm /etc/pam.d/sudo_local`) so `modules/security/sudo/mise.workstation.toml` can write a regular file.

2. Inspect and remove remaining Home Manager symlinks pointing into `/nix/store` (especially `~/.ssh/config`, because `mise bootstrap ssh` refuses to edit a symlink, plus `~/.zshenv`, `~/.config/{zsh,atuin,bat,btop,git,jj,lazygit}`, `~/.claude`, `~/.codex`, `~/.gemini`, `~/.omp/agent`, and `~/.pi/agent`):

   ```sh
   # Preview first:
   find "$HOME" -maxdepth 5 -type l -lname '/nix/store/*' 2>/dev/null

   # Remove once the list looks right:
   find "$HOME" -maxdepth 5 -type l -lname '/nix/store/*' -delete 2>/dev/null
   ```

3. Remove stale theme names or `/nix/store` paths in writable app configs:
   - Delete the `theme` block from `~/.config/herdr-app/settings.json` (previously `nord-dark` / `nord-light`).
   - Delete the `theme` block from `~/.omp/agent/config.yml` (previously `solforge-dark` / `solforge-light`).
   - Delete `auto_update: false` from `~/Library/Application Support/Tern/settings.json` if you want `/Applications/Tern.app` to self-update.
   - Remove any `/nix/store/...` server entries from `~/.pi/agent/mcp.json` (such as the old `computer` MCP server).
   - Remove or replace old `use flake` `.envrc` files in project repositories if you still have `direnv` installed elsewhere.

## Step 4: Bootstrap with `mise`

From this repository checkout, preview the run and then apply:

```sh
./bootstrap --dry-run
./bootstrap
```

Open a new terminal window and verify the cutover:

- `mise --version` and `mise bootstrap status`
- `which ssh` points to `/opt/homebrew/bin/ssh` (from `modules/security/yubikey/mise.workstation.toml`, providing `libfido2` for YubiKey `sk-*` keys)
- `ssh -T git@github.com` and a test `git sign` with your YubiKey
- `nvim` opens LazyVim and bootstraps plugins cleanly
- `fnox list` reads `fnox.toml`

## Step 5: Post-cutover one-time steps

1. Link `memory-wiki` skills, its `omp` extension, and its Tern plugin after `[bootstrap.repos]` clones `~/.local/share/nomos/memory-wiki`:

   ```sh
   nomos-wiki-link
   ```

2. On `hyperion`, re-link private `pi-mono` extensions:

   ```sh
   mise -C ~/src/pi-mono run install -- --with predict --with herdr-title --with antigravity
   ```

3. On `sigil`, once this repository is pushed with signed commits, install the root-owned signed pull daemon:

   ```sh
   mise run pull-setup --env sigil --repo https://github.com/solforged/nomos.git --apply
   ```

## Step 6: Optionally remove Determinate Nix and old state

After rebooting and confirming that login shells, Touch ID `sudo`, `tailnet-sshd`, YubiKey signing, coding agents, and `memory-wiki` jobs all work cleanly without `/nix` on `PATH`, you can remove Nix and leftover Nix/Home Manager state directories:

```sh
/nix/nix-installer uninstall
rm -rf ~/.local/state/nix ~/.local/state/home-manager ~/.cache/nix ~/.config/nix ~/.config/direnv ~/.local/share/direnv
```

Remove `~/.config/sops` once you have confirmed `~/.config/fnox/age.txt` decrypts your secrets. Leave Nix installed if you still work in repositories that rely on `flake.nix`.
