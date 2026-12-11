# Migrating from Nix and Home Manager

Standalone notes for cutting over a Mac currently managed by `nix-darwin` and Home Manager.

## Pre-cutover checklist

- **Existing `~/.config/mise`:** back up or move it aside if it is non-empty before `./bootstrap` links `~/.config/mise` to `.config/mise`.
- **Home Manager dotfile symlinks:** files such as `~/.zshenv`, `~/.config/git/ignore`, and `~/.config/zsh/.zshrc` are read-only symlinks into `/nix/store`. `mise dot apply` reports conflicts until you remove the old symlinks (or pass `--force` once ready to switch ownership).
- **`/etc/pam.d/sudo_local`:** `nix-darwin` installs `/etc/pam.d/sudo_local` as a symlink into `/etc/static/...`. `mise bootstrap` reports it as `unknown` rather than overwriting a symlink; remove the symlink (or uninstall `nix-darwin`) before letting `modules/security/mise.sudo.toml` write a regular file.
- **Homebrew casks:** `[bootstrap.brew] adopt = true` adopts existing apps in `/Applications` in place so macOS privacy permissions (TCC) stay intact.
- **Login shell:** `nix-darwin` sets `UserShell` to `/run/current-system/sw/bin/zsh`. `modules/shell/mise.zsh.toml` sets `login_shell = "/bin/zsh"` so login shells keep working if Nix is uninstalled.
- **YubiKey age identity:** `fnox` reads `~/.config/fnox/age.txt` by default. Copy or symlink an existing `~/.config/sops/age/keys.txt` YubiKey identity stub to `~/.config/fnox/age.txt` so decryption works without re-enrolling keys.
