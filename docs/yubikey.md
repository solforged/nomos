# YubiKey Provisioning & Recovery

`nomos` uses two YubiKeys (primary + backup) strictly for high-trust boundaries:

- **FIDO2:** Resident `ed25519-sk` SSH keys for Git/Jujutsu commit signing, plus account 2FA / passkeys (GitHub, Tailscale/IdP, etc.).
- **PIV:** `age-plugin-yubikey` identities for `sops-nix` fleet secrets administration.
- **OTP & OpenPGP:** Disabled / unused.

Routine fleet SSH and GitHub pushes stay tap-free via per-device keys (or Tailscale SSH on NixOS).

> **Anti-lockout rule:** Always reprovision **one YubiKey at a time**. Confirm recovery codes or your second YubiKey cover all critical 2FA accounts before resetting the first key, and verify Key 1 works everywhere before touching Key 2.

## 1. Inspect before resetting

Plug in one YubiKey at a time and check what is currently stored on it (note that non-resident U2F/2FA registrations do not appear in `fido credentials list`):

```sh
ykman info
ykman fido info
ykman fido credentials list
ykman piv info
ykman openpgp info
```

## 2. Clean-slate reset (one key at a time)

```sh
# Stop accidental touch-sensor OTP dumps in terminals
ykman config usb --disable OTP

# Reset unused / clean-slate applets
ykman openpgp reset
ykman piv reset

# Reset FIDO2/U2F and set a fresh PIN (skip if preserving existing 2FA;
# use `ykman fido credentials delete <id>` to remove only old SSH keys)
ykman fido reset
ykman fido access change-pin
```

## 3. Generate SSH keys on a workstation

Confirm `ssh-keygen` resolves to Nix OpenSSH (with `libfido2`), not macOS `/usr/bin/ssh-keygen`:

```sh
hash -r
which ssh-keygen   # /etc/profiles/per-user/<user>/bin/ssh-keygen
ssh -V             # OpenSSH_10.6p2+
```

Generate the resident YubiKey signing key for each key:

```sh
# Primary YubiKey
ssh-keygen -t ed25519-sk -O resident -O user=nomos-primary \
  -C "yubikey-primary-signing" -f ~/.ssh/id_ed25519_sk_signing

# Swap in backup YubiKey
ssh-keygen -t ed25519-sk -O resident -O user=nomos-backup \
  -C "yubikey-backup-signing" -f ~/.ssh/id_ed25519_sk_signing_backup
```

Generate a dedicated per-device GitHub authentication key (tap-free pushes):

```sh
ssh-keygen -t ed25519 -C "$(scutil --get LocalHostName 2>/dev/null || uname -n)-github" \
  -f ~/.ssh/id_ed25519_github
```

On macOS, store the GitHub key's passphrase once in your Login Keychain so `nomos`'s `SSH_ASKPASS` helper unlocks it automatically into Nix's `ssh-agent` after reboot:

```sh
/usr/bin/security add-generic-password -U -s nomos-ssh-passphrase \
  -a "$HOME/.ssh/id_ed25519_github" -w
```

## 4. Register on GitHub & wire into `nomos`

In **GitHub → Settings → SSH and GPG keys**:

1. Add `~/.ssh/id_ed25519_github.pub` as an **Authentication Key**.
2. Add both `~/.ssh/id_ed25519_sk_signing.pub` and `~/.ssh/id_ed25519_sk_signing_backup.pub` as **Signing Keys** (separate key type from Authentication).
3. Enroll both YubiKeys as FIDO2 security keys under **Password and authentication**.

Add both signing `.pub` strings to `nomos.git.allowedSigners` in `hosts/<host>/default.nix`, then apply:

```sh
cd ~/src/nomos && ./bootstrap
```

## 5. Verify end-to-end

```sh
# Verify GitHub SSH auth (tap-free)
ssh -T git@github.com

# Sign outgoing commits (first push on a repo with no upstream yet: --root)
git sign --root

# Confirm local verification against allowed_signers (expect Good "git" signature)
git log --show-signature -n 3
```

## 6. Setting up a new workstation (macOS or NixOS)

Because the signing keys are FIDO2 **resident** credentials, never copy key handles between machines. Plug in the YubiKey on the new host and pull its handle directly:

```sh
mkdir -p ~/.ssh && chmod 700 ~/.ssh
(cd ~/.ssh && ssh-keygen -K)
mv ~/.ssh/id_ed25519_sk_rk_nomos-primary ~/.ssh/id_ed25519_sk_signing
mv ~/.ssh/id_ed25519_sk_rk_nomos-primary.pub ~/.ssh/id_ed25519_sk_signing.pub
```

To sign temporarily with the backup YubiKey instead of the primary:

```sh
git -c user.signingkey=~/.ssh/id_ed25519_sk_signing_backup.pub commit -S
```

### Unlock the SSH signing key at NixOS desktop login

On a workstation with GNOME Keyring enabled, `nomos` can load the signing key into `ssh-agent` at desktop login. The Login keyring unlocks with your desktop password if the passwords match. The agent keeps the unlocked key handle for its lifetime. The YubiKey still requires a touch per signature.

After applying the configuration, run this once in a desktop terminal. At the prompt, enter the **SSH key file passphrase**, not the FIDO2 PIN:

```sh
key="$HOME/.ssh/id_ed25519_sk_signing"
secret-tool store --collection=/org/freedesktop/secrets/aliases/login \
  --label='SSH signing key passphrase' application nomos-ssh path "$key"
systemctl --user start nomos-unlock-signing-key.service
ssh-add -l
```

To stop loading the key at login and remove it from the current agent:

```sh
key="$HOME/.ssh/id_ed25519_sk_signing"
secret-tool clear application nomos-ssh path "$key"
ssh-add -d "$key.pub"
```

## 7. Provisioning PIV `age` keys for `sops-nix`

With `nomos.secrets.enable = true` (and `yubikeyAdmin = true`), `age`, `sops`, and `age-plugin-yubikey` are installed and `SOPS_AGE_KEY_FILE` points to `~/.config/sops/age/keys.txt` on both macOS and Linux.

Generate one `age` identity on each YubiKey's PIV applet (one key plugged in at a time; touch policy `always` or `cached`, PIN policy `once`):

```sh
age-plugin-yubikey
```

Export the non-secret identity stubs for both YubiKeys into `~/.config/sops/age/keys.txt` (plug each key in once and append):

```sh
mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
age-plugin-yubikey --identity >> ~/.config/sops/age/keys.txt
chmod 600 ~/.config/sops/age/keys.txt
```

List each YubiKey's `age1yubikey1...` recipient to record in `.sops.yaml`:

```sh
age-plugin-yubikey --list
```

Each host managed by `nomos.secrets` uses a dedicated machine key at `/var/lib/sops-nix/key.txt` (`generateKey = true`). To enroll a host in `.sops.yaml`, print its public `age1...` recipient:

```sh
sudo age-keygen -y /var/lib/sops-nix/key.txt
```
