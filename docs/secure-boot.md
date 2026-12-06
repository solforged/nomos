# Secure Boot on NixOS hosts (amarna)

A playbook for turning on UEFI Secure Boot with [Lanzaboote](https://nix-community.github.io/lanzaboote/), then binding disk unlock to it. Nothing here is applied yet; follow it by hand when ready.

## Order of operations

Secure Boot only proves that the bootloader and kernel are yours. On its own it does not protect an **unencrypted disk**: anyone with the drive can still read it from another machine. Do the steps in this order:

1. **Encrypt the disk (LUKS).** amarna's `disko.nix` is plain btrfs today, so this means reinstalling with a LUKS-wrapped btrfs: see [luks-reinstall.md](luks-reinstall.md).
2. **Secure Boot** (this playbook).
3. **Automatic unlock** bound to the Secure Boot state through the TPM, and/or a YubiKey (FIDO2).

Lanzaboote's docs warn that Secure Boot on NixOS "has some sharp edges", and that it has been tested mainly on ThinkPads and Frameworks. Have a NixOS install USB to hand before starting.

## Before you start

- **Set a firmware (BIOS) administrator password.** Without one, anyone at the console can switch Secure Boot off, which defeats it.
- Confirm the current bootloader is systemd-boot: `bootctl status`. It is on every nomos NixOS host.
- Make sure you can reach the firmware setup screen (on ASUS boards, Del at power-on).

## 1. Add Lanzaboote to the flake

In `flake.nix` inputs (v1.2.0 was current when this was written; check the [releases page](https://github.com/nix-community/lanzaboote/releases)):

```nix
lanzaboote = {
  url = "github:nix-community/lanzaboote/v1.2.0";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

Import `inputs.lanzaboote.nixosModules.lanzaboote` in the NixOS module list, and gate the config behind a nomos option so it is enabled per host:

```nix
boot.loader.systemd-boot.enable = lib.mkForce false;  # Lanzaboote replaces it
boot.lanzaboote = {
  enable = true;
  pkiBundle = "/var/lib/sbctl";
};
environment.systemPackages = [ pkgs.sbctl ];  # debugging and key management
```

The `editor = false` and `configurationLimit` settings in `modules/nixos/base.nix` apply to systemd-boot. Check that Lanzaboote's equivalents (`boot.lanzaboote.configurationLimit`, if present) carry them over.

## 2. Create keys and rebuild

```sh
sudo sbctl create-keys          # stored in /var/lib/sbctl; the secret key is root-only
sudo nixos-rebuild switch --flake .#amarna
sudo sbctl verify
```

`sbctl verify` should show ✓ for the Lanzaboote-signed EFI images. Kernel image files (`kernel-*` / `*-bzImage.efi`) showing as **not signed** is expected: Lanzaboote's stub verifies them by hash instead.

Back up `/var/lib/sbctl` to secure, encrypted storage. It is outside nix and is not reproducible.

## 3. Put the firmware in setup mode

Reboot into firmware setup (`systemctl reboot --firmware-setup`). On ASUS desktop boards (the ProArt X870E), go to **Boot → Secure Boot → Key Management** and **delete the Platform Key (PK)** only. Menu names vary between firmware versions.

On amarna (as of December 2026) the firmware is **already in setup mode with no active keys at all**: no PK, KEK, db or dbx, only the factory `*Default` copies. Check with `ls /sys/firmware/efi/efivars | grep -E '^(PK|KEK|db|dbx)-'`. In that state, first choose **Restore Factory Keys** (or "Install default Secure Boot keys") so the dbx is populated, then delete the PK as above.

- Do **not** choose "Clear all Secure Boot keys" or anything equivalent: that also removes the **dbx**, the list of revoked, known-bad bootloaders.
- Leave Secure Boot itself disabled for now. Save and boot back into NixOS.

## 4. Enroll keys, keeping Microsoft's

```sh
sudo sbctl enroll-keys --microsoft
```

`--microsoft` is **required on amarna**. The NVIDIA card's option ROM, the firmware it runs before the OS loads, is signed with Microsoft's UEFI key. Without that key the GPU may show nothing until Linux starts, or block boot entirely. Afterwards, confirm the dbx is still populated, for example by checking the size of `/sys/firmware/efi/efivars/dbx-*`.

## 5. Turn Secure Boot on and confirm

Reboot into firmware setup, enable Secure Boot, save, and boot. Then:

```sh
bootctl status | grep 'Secure Boot'   # expect: Secure Boot: enabled (user)
```

NVIDIA's kernel modules still load: nixpkgs kernels don't turn on kernel lockdown or enforce module signatures, and Lanzaboote doesn't change that.

## 6. Firmware updates afterwards

`fwupd` is enabled fleet-wide. Its UEFI capsule updates (BIOS, some SSDs) boot a fwupd EFI binary, which Secure Boot now has to trust. If `fwupdmgr update` refuses or the update fails to apply, either sign fwupd's EFI binary with sbctl or apply BIOS updates from the firmware's own updater (ASUS EZ Flash) using a USB stick. Device firmware updated from the OS, such as NVMe or peripherals, is unaffected.

## 7. Automatic unlock (after LUKS exists)

This part is standard systemd tooling, not covered by Lanzaboote's docs. The encrypted layout comes from [luks-reinstall.md](luks-reinstall.md). NixOS's initrd is systemd-based, so enrolled tokens are tried automatically with no extra config. Enroll all three, in this order:

```sh
dev=/dev/disk/by-partlabel/disk-main-root
# TPM2: unlocks unattended, but only while the Secure Boot state (PCR 7)
# matches and nothing has been unlocked yet this boot (PCR 15 still zero).
sudo systemd-cryptenroll --tpm2-device=auto \
  --tpm2-pcrs=7+15:sha256=0000000000000000000000000000000000000000000000000000000000000000 "$dev"
# Each YubiKey (FIDO2), one at a time: touch to unlock when the TPM binding breaks.
sudo systemd-cryptenroll --fido2-device=auto "$dev"
# Printable recovery key; store it offline.
sudo systemd-cryptenroll --recovery-key "$dev"
```

- **PCR 7** covers the Secure Boot policy and keys, so changing them (or disabling Secure Boot) stops TPM unlock, and you fall back to a YubiKey, the passphrase or the recovery key. Re-enroll afterwards with `--wipe-slot=tpm2` added to the first command.
- **PCR 15** blocks a known attack on TPM-only unlock: swap the encrypted partition for one the attacker controls, let your initrd boot into it, then ask the TPM for the real key again, since PCR 7 still matches. amarna's crypttab sets `tpm2-measure-pcr=yes`, so the first unlock of any volume extends PCR 15, and a TPM policy that requires PCR 15 to be zero won't release the key a second time. Give the zero value literally, as above: on the running system PCR 15 is no longer zero.
- Binding firmware PCRs (0, 2) as well is stricter, but breaks on every BIOS or option ROM update.
- The 9950X's TPM is firmware inside the CPU, so the attacks that sniff a discrete TPM's bus don't apply.
- Keep the original passphrase slot. TPMs can be brittle, and Lanzaboote's README recommends a backup passphrase or recovery key.

## Recovery

- **Won't boot after enrolling or enabling:** enter firmware setup (needs the admin password), disable Secure Boot, boot, then fix and re-run `sbctl verify`.
- **Bad generation:** older generations stay selectable in the boot menu; with the editor disabled you can still pick one, just not edit its command line.
- **Lost `/var/lib/sbctl`:** firmware setup mode again, then `sbctl create-keys` and `enroll-keys --microsoft` from step 2.

## Sources

- Lanzaboote docs: [Prepare your system](https://nix-community.github.io/lanzaboote/getting-started/prepare-your-system.html), [Enable Secure Boot](https://nix-community.github.io/lanzaboote/getting-started/enable-secure-boot.html)
- [Lanzaboote README](https://github.com/nix-community/lanzaboote) (Measured Boot notes)
- `man systemd-cryptenroll`
