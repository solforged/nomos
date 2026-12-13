# Deploying hardened Omarchy on `amarna`

Step-by-step runbook for installing Omarchy 4.6+ on `amarna` (Ryzen 9 9950X, Asus ProArt X870E, RTX PRO 6000 Blackwell 96 GB), turning on its signed `systemd-boot` Secure Boot stack, and bootstrapping `nomos`.

## Before you reinstall

Back up host state you want to preserve before wiping `/dev/nvme0n1`:

- `~/.ssh/` (host and GitHub SSH keys, including `~/.ssh/id_ed25519_github`).
- `~/.config/fnox/age.txt` (YubiKey PIV identity stub) and any local `~/.config/fnox/config.toml`.
- `~/.local/share/nomos/archives/` (staged invite-only release tarballs such as Tern).
- Local model weights, game saves, or project worktrees that are not pushed to a remote.

## Step 1: Firmware settings (Asus ProArt X870E)

Confirm these UEFI settings before booting the Omarchy installer:

- Above 4G Decoding and Re-Size BAR Support: enabled (required for Blackwell PCIe BAR mapping alongside TPM and Secure Boot).
- ErP Ready: enabled (drains standby USB power to prevent warm-reboot Bluetooth firmware lockups).
- AMD fTPM / TPM 2.0: enabled with the SHA-256 PCR bank active.
- IOMMU / AMD-Vi: enabled.
- Secure Boot: disabled for the initial ISO install.

## Step 2: Install Omarchy 4.6+

1. Verify the ISO signature against Omarchy's release key (`40DFB630FF42BCFFB047046CF0134EE680CAC571`) before writing the USB stick.
2. Connect wired Ethernet during installation in case the live ISO kernel predates MediaTek MT7927 Wi-Fi 7 support.
3. Install with full-disk LUKS2 encryption (passphrase at boot) and the default `systemd-boot` backend on GPT.
4. Create user `admin` and set hostname `amarna`.

## Step 3: First-boot OS security (before `nomos`)

Run these steps once on the freshly installed desktop before applying `nomos`:

1. Disable single-user `greetd` autologin so the greeter always prompts after boot:

   ```sh
   sudo omarchy-system-login --no-autologin
   ```

2. Pull current system packages (`linux-omarchy` and lockstep-signed `linux-omarchy-nvidia-open`) and reboot if prompted:

   ```sh
   omarchy update
   ```

3. Enable Omarchy Secure Boot through `Setup > Security > Secure Boot` (or `sudo omarchy boot secure enable`). Clear Secure Boot keys into Setup Mode when prompted, then set ASUS OS Type to Windows UEFI Mode after enrollment. Verify every check passes after rebooting:

   ```sh
   sudo omarchy boot secure status
   ```

   All 14 checks should print `PASS`, including `lockdown` (`[integrity]`), `unsigned modules` (untainted `nvidia-open`), `kexec disabled`, and `BPF LSM + BTF`.

4. Enroll your primary YubiKey for `sudo` and `polkit`, then append your backup YubiKey to `/etc/fido2/fido2`:

   ```sh
   omarchy-setup-security-fido2
   pamu2fcfg -n | sudo tee -a /etc/fido2/fido2 >/dev/null
   ```

5. Delete the LocalSend ports Omarchy's installer adds to UFW (`mise` keeps its own firewall rules separate from existing UFW rules):

   ```sh
   sudo ufw delete allow 53317/tcp
   sudo ufw delete allow 53317/udp
   ```

6. Move aside Omarchy's one-shot `/etc/skel` dotfiles that `nomos` owns directly so `./bootstrap` links them cleanly:

   ```sh
   mkdir -p ~/.config/omarchy-skel-backup
   for p in \
       ~/.config/btop/btop.conf \
       ~/.config/ghostty/config \
       ~/.config/git/config \
       ~/.config/herdr/config.toml \
       ~/.config/hypr/autostart.lua \
       ~/.config/hypr/bindings.lua \
       ~/.config/hypr/hyprland.lua \
       ~/.config/hypr/input.lua \
       ~/.config/hypr/looknfeel.lua \
       ~/.config/hypr/monitors.lua \
       ~/.config/lazygit/config.yml \
       ~/.config/nvim \
       ~/.config/obsidian/user-flags.conf; do
       [ -e "$p" ] && mv "$p" ~/.config/omarchy-skel-backup/
   done
   ```

   If `~/.config/mise` exists and is non-empty, move it aside to `~/.config/mise.bak` as well.

## Step 4: Bootstrap `nomos`

Before the first apply, restore `~/.local/share/nomos/archives/Tern-<version>-linux-x86_64.tar.gz` from backup on `amarna`. Use the version and SHA-256 in [the Linux Tern module](../modules/apps/tern/mise.linux-tern.toml). Neither Git nor a remote deploy supplies this archive.

Bootstrap also deploys the `github-dark` and `github-light` Omarchy themes (Primer palette, matching Neovim's `github_dark_default` and `github_light_default`) from `config/omarchy/themes/`, and sets `github-dark` unless the host is already on either GitHub theme. Omarchy has no light/dark mode switch, so Light is a manual `omarchy theme set github-light` and Dark is `omarchy theme set github-dark`. The wallpapers are solid GitHub canvas colors. After editing a `colors.toml`, re-run `omarchy theme set <slug>`. The browser policy and boot splash retints need `pkexec`; if `omarchy theme set` reports them as failed (as from an agent shell), re-run it from a desktop terminal.

Bootstrap enables Omarchy's graphical SSH agent (`gcr-ssh-agent.socket`). Log out and back in after applying to pick it up in desktop apps and terminals. The first use of a passphrase-protected key offers to remember its passphrase in GNOME Keyring; bootstrap does not store any passphrases.

Clone `nomos`, preview the plan, and apply from an Omarchy desktop terminal. Bootstrap adds the built-in Tailscale widget next to the network indicator, leaving it in place if it's already on the bar. If you bootstrap outside the desktop, add it later from an Omarchy terminal with `omarchy bar put omarchy.tailscale --after omarchy.network`.

```sh
git clone https://github.com/solforged/nomos.git ~/src/nomos
cd ~/src/nomos
./bootstrap --dry-run
./bootstrap
```

Applying `amarna` installs Zsh, Ghostty, Tern (from the pinned tarball staged in `~/.local/share/nomos/archives/`, set as default in `~/.config/xdg-terminals.list`), IBM Plex fonts, YubiKey/PC/SC packages, and Tailscale; deploys `nomos` dotfiles and Hyprland overrides; writes kernel sysctls, module blacklists, coredump limits, `sudoers` tightening (`passwd_tries=3`, `timestamp_timeout=0`), and the `polkit` rule requiring admin authentication for `org.omarchy.pkg-add-curated.*`; masks `avahi-daemon`, `cups`, `docker.socket`, and `bolt`; configures Tailnet-only `sshd` (`05-nomos-tailnet.conf`) with UFW allowing port 22 on `tailscale0` only; and enables user `systemd` timers for `memory-wiki`.

Run the first apply from an interactive terminal. If `amarna` needs a Tailscale login, bootstrap prints a sign-in URL after configuring `tailscaled`, OpenSSH, and UFW. Open the URL and authorize the device in your tailnet. Tailscale SSH stays off; OpenSSH handles key authentication. Reruns leave an already signed-in device alone. Dry runs, noninteractive runs, and remote deploys do not enroll the device.

If sign-in times out or you ran bootstrap unattended, finish enrollment from a local terminal with `sudo tailscale up --ssh=false`.

Bootstrap also mounts the codex NAS's `data` share at `/mnt/codex/data` over the tailnet, on first access, so boot never waits for Tailscale. The first interactive run stores the SMB password in `/etc/nomos/codex-smb.cred` (root, `0600`). It reads the password from GNOME Keyring if GNOME Files saved it there, and asks for it otherwise. To change the password, delete that file and run bootstrap again.

## Step 5: Post-bootstrap one-time setup

1. Restore `~/.ssh/id_ed25519_github` and `~/.config/fnox/age.txt` with `0600` permissions.

2. Install Brave from the AUR (`yay -S brave-bin` or via Omarchy's browser menu) and set it as default (`~/.config/brave-flags.conf` is already deployed by `nomos`):

   ```sh
   xdg-settings set default-web-browser brave-browser.desktop
   ```

3. Install the signed Bramble desktop AppImage and register its launcher entry (upgrades then happen in-app):

   ```sh
   nomos-bramble-install
   ```

4. When ready for gaming, install Steam through Omarchy's gaming menu (`omarchy-install-gaming-gpu-lib32`) so `multilib` and 32-bit NVIDIA libraries (`lib32-nvidia-utils`) are configured cleanly.

Bootstrap links `memory-wiki` skills and extensions automatically. Run `nomos-wiki-link` if you install another client later.

## Step 6: Verify security posture

Run these checks after rebooting into the bootstrapped system:

```sh
sudo omarchy boot secure status
sudo ufw status verbose
systemctl is-enabled avahi-daemon cups.socket docker.socket bolt || true
sysctl kernel.kptr_restrict net.core.bpf_jit_harden fs.suid_dumpable
mise bootstrap status
```

Confirm also that `pkexec /usr/bin/omarchy-pkg-add-curated github-cli` prompts for administrator authentication rather than running silently, and that `ssh amarna` works over Tailscale with key auth while rejecting passwords.

## Notes on upgrades

- Use `omarchy update` for the OS and system `mise`. To avoid partial Arch upgrades, `mise run upgrade`, `mise run switch --update`, and `mise run switch --upgrade` skip the package phase. Run plain `mise run switch` to install missing packages.
- `mise run upgrade` upgrades tools and includes `--update`, which can fast-forward the Nomos checkout linked from `~/.config/mise` as well as managed repositories.
- `agy`, `claude`, `codex`, `oh-my-pi`, and `pi` explicitly set `minimum_release_age = "24h"`. This limits new releases for those tools, not the whole fleet. Omarchy runs `MISE_MINIMUM_RELEASE_AGE=0 mise up`; don't rely on a global lockfile or a later upgrade to roll back installed versions.
- Omarchy's `omarchy-settings` upgrades overwrite `/etc/security/faillock.conf` (`deny = 10`) from `etc-overrides/`. Leaving `faillock` alone on a local workstation avoids fighting package scriptlets; SSH authentication is key-only and restricted to `tailscale0`.
- Keep `Setup > Security > Passwordless Sudo` and `Setup > Security > Passwordless Login` off on `amarna`.
