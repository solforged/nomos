# Reinstalling amarna with an encrypted disk

amarna was installed on plain btrfs. This runbook reinstalls it with the root partition in LUKS2, the first step of the order in [secure-boot.md](secure-boot.md): encrypt, then Secure Boot, then automatic unlock.

The layout lives in one commit on the `amarna-luks` branch ("Encrypt amarna's root with LUKS2"). It is kept off the main line because switching the current, unencrypted install to it would leave it unbootable.

Between the reinstall and the TPM enrollment at the end of secure-boot.md, every boot asks for the passphrase at the console, so unattended reboots don't work until then.

## Why reinstall rather than encrypt in place

`cryptsetup reencrypt --encrypt --reduce-device-size 32M` can encrypt the existing btrfs partition from a live USB and keep the data. It is resumable, but it can't reach plaintext that the SSD has already remapped out of view: old copies of blocks stay readable in spare flash. A reinstall that starts with a cryptographic erase of the drive removes those as well, so it is the cleaner choice here.

## 1. Before wiping

1. **Get the config off the disk.** Sign and push the main branch and `amarna-luks`; the installer pulls from GitHub, and local branches are lost with the disk. If the main branch was rebased while signing, rebase `amarna-luks` onto it first.
2. **Back up what Nix doesn't rebuild** to an external drive or another host:

   | Path | Why |
   | --- | --- |
   | `/home/admin` | Repos with unpushed work, `~/.ssh`, app data (Signal, Obsidian, Zotero). Steam libraries can be re-downloaded instead. |
   | `/var/lib/tailscale` | Keeps the node's identity and tailnet IP; otherwise re-authenticate and update ACLs. |
   | `/var/lib/sops-nix/key.txt` | Only if amarna was added as a sops recipient. |

   For example, with an external drive at `/mnt/backup` (btrfs `send` keeps everything, including reflinks):

   ```sh
   sudo btrfs subvolume snapshot -r /home /home/.pre-luks
   sudo btrfs send /home/.pre-luks | zstd > /mnt/backup/amarna-home.btrfs.zst
   sudo tar -C / -cf /mnt/backup/amarna-var.tar var/lib/tailscale
   ```

3. **Push the memory-wiki clone** (`git -C ~/.local/share/memory-wiki push`).

## 2. Erase and install from the NixOS ISO

Boot the minimal ISO over wired Ethernet, then:

1. **Confirm the drive** is `/dev/nvme0n1`: `ls -l /dev/disk/by-id/nvme-*`.
2. **Cryptographically erase it.** This discards the drive's internal key, so every flash cell, including remapped ones, becomes unreadable:

   ```sh
   nix-shell -p nvme-cli --run 'sudo nvme id-ctrl -H /dev/nvme0n1 | grep -i "crypto erase"'
   nix-shell -p nvme-cli --run 'sudo nvme format /dev/nvme0n1 --ses=2'
   ```

   If crypto erase isn't listed as supported, use `--ses=1` (user-data erase) instead.

3. **Partition and format with the branch's layout.** disko asks for the LUKS passphrase; use a long one, since it remains the fallback for every other unlock method:

   ```sh
   sudo nix --experimental-features "nix-command flakes" run github:nix-community/disko -- \
     --mode destroy,format,mount --flake github:solforged/nomos/amarna-luks#amarna
   ```

4. **Install**, following steps 3 and 4 of the host bootstrap playbook in the memory-wiki. Clone the `amarna-luks` branch, and keep the committed `hardware-configuration.nix`, since the hardware hasn't changed:

   ```sh
   sudo mkdir -p /mnt/home/admin/src
   sudo nix --experimental-features "nix-command flakes" shell nixpkgs#git -c \
     git clone -b amarna-luks https://github.com/solforged/nomos.git /mnt/home/admin/src/nomos
   sudo nixos-install --flake /mnt/home/admin/src/nomos#amarna --no-root-passwd
   sudo nixos-enter --root /mnt -c 'passwd admin'
   sudo chown -R 1000:100 /mnt/home/admin/src
   sudo reboot
   ```

   The first boot asks for the LUKS passphrase.

## 3. After the first boot

1. **Restore** the backups. For `/home`, receive the stream next to the new subvolume and copy back what you need, rather than replacing `@home` wholesale:

   ```sh
   zstd -dc /mnt/backup/amarna-home.btrfs.zst | sudo btrfs receive /home
   ```

   Stop `tailscaled` before restoring `/var/lib/tailscale`.

2. **Merge `amarna-luks`** into the main branch; from here on it is the real layout.
3. **Register the YubiKeys for sudo and polkit** if that wasn't done before the wipe. Their registrations live in the repo, so they survive the reinstall.
4. **Continue with [secure-boot.md](secure-boot.md)**, step 1. Its last step enrolls TPM2, the YubiKeys and a recovery key for disk unlock.
