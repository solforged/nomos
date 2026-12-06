# Encrypted disk and Secure Boot (amarna)

How amarna is reinstalled with its root in LUKS2, UEFI Secure Boot through [Lanzaboote](https://nix-community.github.io/lanzaboote/), and disk unlock bound to the TPM. The `provision` script (`lib/provision.sh`) runs the steps; this page is the runbook, then the reasons behind it and how to recover.

The order matters. Secure Boot only proves the bootloader and kernel are yours; it does nothing for a disk that another machine can read. TPM unlock has to come last, because it is bound to the final Secure Boot state.

The config lives in two places:

- `nomos.nixos.secureBoot.enable` (in `modules/nixos/base.nix`), which enables Lanzaboote with automatic key generation and enrollment.
- `hosts/amarna`, which turns that option on and wraps the root in LUKS2 (`disko.nix`). Only a reinstall can apply it: switching an unencrypted install to this config would leave it unbootable.

## Runbook

### 1. Firmware, once

Reboot into firmware setup (`systemctl reboot --firmware-setup`; Del at power-on on ASUS boards). On the ProArt X870E:

1. **Set an administrator password.** Without one, anyone at the console can turn Secure Boot off.
2. **Boot → Secure Boot → Key Management:** choose **Restore Factory Keys**, then **delete only the Platform Key (PK)**. Restoring fills the dbx, the list of revoked bootloaders, which is empty on amarna today. Deleting the PK puts the firmware in setup mode so the new keys can be enrolled. Don't use "Clear all Secure Boot keys": it empties the dbx again.
3. **Secure Boot → OS Type: Windows UEFI mode.** This makes the firmware enforce Secure Boot as soon as a PK is enrolled.

Menu names vary between firmware versions. `provision install` refuses to start unless the firmware is in setup mode with a populated dbx.

### 2. Back up and push

On the current system, with a USB drive formatted as ext4 or exFAT (FAT32 can't hold a file over 4 GiB) mounted at, say, `/run/media/admin/usb`:

```sh
nix run ~/src/nomos#provision -- backup /run/media/admin/usb
```

This archives `/home/admin` (without caches, Steam and container images), `/var/lib/tailscale` (keeping the node's identity) and the sops-nix key, if there is one. Make sure `main` is signed and pushed, since the installer pulls from GitHub, and push the memory-wiki clone too.

### 3. Install from the NixOS ISO

Boot the minimal ISO over wired Ethernet. Mount the USB drive anywhere except `/mnt`, then:

```sh
sudo mkdir /run/usb && sudo mount /dev/sdX1 /run/usb
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:solforged/nomos#provision -- install /run/usb
```

After checking the firmware, TPM and backup, it asks you to type the host name to confirm, and asks for the LUKS passphrase once. Then it:

1. Cryptographically erases the NVMe drive. This discards the drive's internal key, so old plaintext in remapped flash becomes unreadable too.
2. Partitions and encrypts with disko, and restores the backup.
3. Installs with `nixos-install` and asks for your login password.
4. Enrolls each YubiKey you insert (FIDO2) and prints a recovery key. Store it offline or in Proton Pass.

If it stops after `nixos-install` (a failed YubiKey enrollment, a mistyped password), don't reinstall. From the same ISO, finish the remaining steps on the installed disk:

```sh
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:solforged/nomos#provision -- enroll
```

It asks for the LUKS passphrase, mounts the disk, then repeats the YubiKey, recovery key and password steps. The first YubiKey you enroll and the new recovery key replace any from an earlier run.

### 4. First boots

Remove the USB drive and reboot. Unlock with the passphrase each time until the last step.

1. **First boot:** Lanzaboote generates Secure Boot keys in `/var/lib/sbctl`, re-signs the boot files and reboots on its own.
2. **Next boot:** systemd-boot enrolls the keys, including Microsoft's, into the firmware, which may reboot once more. Secure Boot now enforces.
3. Log in and bind the TPM:

   ```sh
   nix run ~/src/nomos#provision -- finish
   ```

   It checks that Secure Boot is enforcing, shows `sbctl verify`, and enrolls TPM2 behind a PIN you choose. From the next boot the disk unlocks with that PIN, as long as the Secure Boot state is unchanged.

## How it works

### Disk

- Root is a LUKS2 volume (`cryptroot`) on the `disk-main-root` partition, holding the same btrfs subvolumes as before. `/boot` (the ESP) stays unencrypted; Lanzaboote's signed stub checks the kernel and initrd by hash.
- `allowDiscards` lets TRIM through. That reveals which blocks are free, not what's in them.
- disko reads the passphrase from `/tmp/luks-passphrase`, which `provision install` writes on the installer's tmpfs and shreds on exit. The passphrase slot stays as the fallback for every other unlock method.

### Secure Boot

- **Microsoft's keys are enrolled** alongside yours. The NVIDIA card's option ROM, the firmware it runs before the OS, is signed with Microsoft's UEFI key. Without it the GPU may show nothing until Linux starts, or boot may fail.
- **This is trust on first use.** The first boot runs unsigned, while the firmware is still in setup mode.
- **Older generations stay bootable.** They are all signed with your keys. The boot entry editor stays off (`editor = false`), and with Secure Boot on, the stub ignores edits to the command line anyway.
- **Back up the keys.** Copy `/var/lib/sbctl` to encrypted storage: it's outside Nix and can't be rebuilt.
- **NVIDIA's kernel modules still load:** nixpkgs kernels don't enforce module signatures, and Lanzaboote doesn't change that.

### TPM unlock (`provision finish`)

```sh
systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-with-pin=yes \
  --tpm2-pcrs=7+15:sha256=0000000000000000000000000000000000000000000000000000000000000000 \
  /dev/disk/by-partlabel/disk-main-root
```

- **PCR 7** records the Secure Boot policy and which key authorized the bootloader. Booting anything not signed by your db key, or disabling Secure Boot, changes it, so the TPM won't release the disk key.
- **PCR 15 blocks a known attack on TPM-only unlock.** The attacker swaps the encrypted partition for one they control, lets your initrd unlock it with their passphrase, then asks the TPM for the real key, since PCR 7 still matches. amarna's crypttab sets `tpm2-measure-pcr=yes`, so the first unlock of any volume extends PCR 15. A policy requiring PCR 15 to be zero then refuses a second release. The zero value is given literally because on a running system PCR 15 is no longer zero.
- **The PIN plays the part of FileVault's password.** Without one, anyone who powers the machine on reaches the login screen with the disk already unlocked, and can attack the running system from there. The TPM checks the PIN itself and counts wrong guesses against its dictionary-attack lockout, so a short PIN holds up. A wrong PIN drops to the passphrase prompt, which also takes the recovery key.
- **The cost is unattended reboots.** After a power loss or a remote `nh os boot`, amarna waits at the PIN prompt. To reboot remotely, add initrd SSH to type the PIN, or enroll without `--tpm2-with-pin`.
- **crypttab names the TPM** (`tpm2-device=auto`). `tpm2-measure-pcr=yes` turns off systemd's token plugins, which would otherwise find the TPM token by themselves; without the option the initrd asks only for the passphrase.
- **The YubiKeys aren't used at boot**, for the same reason. Their FIDO2 slots unlock the disk from a rescue system: `systemd-cryptsetup attach cryptroot /dev/disk/by-partlabel/disk-main-root - fido2-device=auto`.
- **Firmware PCRs (0, 2) aren't bound.** That would be stricter but breaks on every BIOS or option ROM update. Lanzaboote's measured boot (systemd-pcrlock) would cover those and update the policy on each rebuild, but systemd still calls pcrlock experimental.
- **No bus-sniffing risk.** The 9950X's TPM is firmware inside the CPU, so attacks that sniff a discrete TPM's bus don't apply.

### Firmware updates

`fwupd` is enabled fleet-wide. UEFI capsule updates (BIOS, some SSDs) boot a fwupd EFI binary that Secure Boot has to trust. If `fwupdmgr update` refuses, or the update fails to apply, update the BIOS from the firmware's own updater (ASUS EZ Flash) with a USB drive instead. Device firmware updated from the OS (NVMe, peripherals) is unaffected.

## Recovery

- **TPM unlock stops working** after a Secure Boot key change or a firmware reset: boot falls back to the passphrase prompt; unlock with the passphrase or recovery key, then run `provision finish` again.
- **Won't boot after enrollment:** enter firmware setup (needs the admin password), set OS Type to Other OS to stop enforcing, boot, and check `sbctl verify`.
- **Bad generation:** pick an older one in the boot menu.
- **Lost `/var/lib/sbctl`:** put the firmware back in setup mode (delete the PK), delete `/var/lib/sbctl` and `/boot/loader/keys/auto`, and reboot. Lanzaboote then generates and enrolls new keys.
- **Lost every unlock method:** the data is gone. That's the point, so keep the recovery key somewhere you can reach without this machine.

## Sources

- Lanzaboote docs: [Automatic provisioning](https://nix-community.github.io/lanzaboote/explanation/automatic-provisioning.html), [Automatically enroll keys](https://nix-community.github.io/lanzaboote/how-to-guides/automatically-enroll-keys.html), [Measured boot](https://nix-community.github.io/lanzaboote/explanation/measured-boot.html)
- `man systemd-cryptenroll`, `man crypttab` (`tpm2-measure-pcr`)
- `man nvme-format` (`--ses`)
