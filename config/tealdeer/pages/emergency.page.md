# emergency

> Offline triage and recovery reference for nomos macOS hosts.
> Lookup keys: `Alt-T` (inline tldr), `Alt-H` (man + `&` filter in moor), `Ctrl-G` (navi), `Ctrl-R` (atuin), `hlp <cmd>`.

- Find which process holds a listening TCP port:

`lsof -iTCP:{{port}} -sTCP:LISTEN -P -n`

- List all listening TCP sockets on the host:

`lsof -iTCP -sTCP:LISTEN -P -n`

- Inspect largest directories in the current path:

`du -sh * | sort -hr | head -n 20`

- Inspect or restart a user LaunchAgent:

`launchctl print gui/$(id -u)/{{label}}; launchctl kickstart -k gui/$(id -u)/{{label}}`

- Check Tailscale status and published TCP/HTTPS services:

`/Applications/Tailscale.app/Contents/MacOS/Tailscale status && /Applications/Tailscale.app/Contents/MacOS/Tailscale serve status`

- Diagnose a failing SSH connection with verbose auth/key trace:

`ssh -vvv -o IdentitiesOnly=yes {{host}}`

- Recover lost Git commits or undo a Jujutsu mistake:

`git reflog; jj op log && jj undo`

- Decrypt fleet secrets using the backup YubiKey instead of default key file:

`FNOX_AGE_KEY_FILE=~/.config/fnox/age.txt fnox exec -- {{command}}`

- Inspect or force an unattended signed pull run on `sigil`:

`sudo /usr/local/libexec/mise bootstrap pull status && sudo /usr/local/libexec/mise bootstrap pull run --force`
