# Reinstall a disko-managed NixOS host with LUKS2, Secure Boot and TPM2
# unlock. See docs/secure-boot.md. FLAKE (this flake's source) is set by
# the Nix wrapper.

export NIX_CONFIG="extra-experimental-features = nix-command flakes"

usage() {
  cat <<'EOF'
Usage:
  provision backup <dir>           On the old system: archive home and service state to <dir>.
  provision install <dir> [host]   From the NixOS ISO, as root: erase, encrypt, restore, install.
  provision finish                 On the new system, once Secure Boot enforces: bind the TPM.

<dir> is a mounted USB drive (ext4 or exFAT); [host] defaults to amarna.
EOF
}

die() {
  printf 'provision: %s\n' "$*" >&2
  exit 1
}

# Data byte of an EFI global variable (the first four bytes are attributes).
efi_var() {
  local f=/sys/firmware/efi/efivars/$1-8be4df61-93ca-11d2-aa0d-00e098032b8c
  [ -e "$f" ] && od -An -tu1 -j4 -N1 "$f" | tr -d ' '
}

# The LUKS partition disko creates for disk "main", partition "root".
luks_dev=/dev/disk/by-partlabel/disk-main-root
pcr15_zero=0000000000000000000000000000000000000000000000000000000000000000
keyfile=/tmp/luks-passphrase

cmd_backup() {
  local dir=$1 user archive
  user=$(id -un)
  archive="$dir/$(uname -n)-backup.tar.zst"
  case "$(findmnt -no FSTYPE --target "$dir")" in
    vfat) die "$dir is FAT32, which caps files at 4 GiB; use ext4 or exFAT" ;;
  esac
  local paths=("home/$user" var/lib/tailscale)
  [ -e /var/lib/sops-nix/key.txt ] && paths+=(var/lib/sops-nix)
  echo "Archiving ${paths[*]} to $archive"
  # Caches, Steam and container images are re-downloadable.
  sudo tar --numeric-owner --acls --xattrs -C / -cpf - \
    --exclude="home/$user/.cache" \
    --exclude="home/$user/.local/share/Steam" \
    --exclude="home/$user/.local/share/containers" \
    --exclude="home/$user/.local/share/Trash" \
    "${paths[@]}" | zstd -T0 -3 >"$archive"
  sync
  ls -lh "$archive"
}

cmd_install() {
  local dir=$1 host=$2 archive disk user fna ses reply pass1 pass2
  [ "$(id -u)" -eq 0 ] || die "run as root from the NixOS installer"
  archive="$dir/$host-backup.tar.zst"
  [ -f "$archive" ] || die "no $archive (run 'provision backup' on the old system)"
  case "$(realpath "$dir")" in /mnt | /mnt/*) die "mount the backup outside /mnt, which disko uses" ;; esac

  # Every check runs before anything is erased.
  [ "$(efi_var SetupMode)" = 1 ] ||
    die "firmware is not in setup mode: in Secure Boot > Key Management, delete the PK"
  local dbx=(/sys/firmware/efi/efivars/dbx-*)
  [ -e "${dbx[0]}" ] ||
    die "the firmware's dbx is empty: Restore Factory Keys, then delete only the PK"
  [ -e /dev/tpmrm0 ] || die "no TPM2 device"
  disk=$(nix eval --raw "$FLAKE#nixosConfigurations.$host.config.disko.devices.disk.main.device")
  user=$(nix eval --raw --file "$FLAKE/hosts" "$host.user")
  [ -b "$disk" ] || die "$disk does not exist"

  lsblk -o NAME,SIZE,MODEL "$disk"
  read -rp "Erase $disk and install $host? Type the host name to continue: " reply
  [ "$reply" = "$host" ] || die "aborted"

  read -rsp "LUKS passphrase (the fallback for every other unlock): " pass1
  echo
  read -rsp "Again: " pass2
  echo
  if [ -z "$pass1" ] || [ "$pass1" != "$pass2" ]; then
    die "passphrases are empty or differ"
  fi
  # disko's passwordFile for amarna; on the installer's tmpfs, shredded on exit.
  trap 'shred -u "$keyfile" 2>/dev/null || true' EXIT
  (umask 077 && printf '%s' "$pass1" >"$keyfile")
  unset pass1 pass2

  # Cryptographic erase discards the drive's media key, so remapped flash
  # can't keep old plaintext; fall back to a user-data erase.
  fna=$(nvme id-ctrl "$disk" -o json | jq .fna)
  ses=$((fna & 4 ? 2 : 1))
  echo "Erasing $disk (secure erase setting $ses)"
  nvme format "$disk" --ses="$ses" --force

  disko --mode destroy,format,mount --yes-wipe-all-disks --flake "$FLAKE#$host"

  echo "Restoring $archive"
  zstd -dc "$archive" | tar --numeric-owner --acls --xattrs -xpf - -C /mnt

  # Unsigned on this boot; Lanzaboote generates and enrolls keys on the next.
  nixos-install --flake "$FLAKE#$host" --no-root-passwd --no-channel-copy
  echo "Set the login password for $user:"
  nixos-enter --root /mnt -c "passwd $user"

  while read -rp "Enroll a YubiKey for disk unlock? Insert it and press Enter, or type n: " reply &&
    [ "$reply" != n ]; do
    systemd-cryptenroll --unlock-key-file="$keyfile" --fido2-device=auto "$luks_dev"
  done
  echo "Recovery key: store it offline or in Proton Pass."
  systemd-cryptenroll --unlock-key-file="$keyfile" --recovery-key "$luks_dev"

  cat <<EOF

Installed. Remove the USB drive and reboot. Then:
  1. Unlock with the passphrase or a YubiKey. On this first boot the system
     creates its Secure Boot keys and reboots by itself; systemd-boot then
     enrolls them, and the firmware may reboot once more.
  2. Log in and run: nix run ~/src/nomos#provision -- finish
EOF
}

cmd_finish() {
  if [ "$(efi_var SecureBoot)" != 1 ] || [ "$(efi_var SetupMode)" != 0 ]; then
    die "Secure Boot is not enforcing yet. If keys are enrolled, set the firmware's OS Type to Windows UEFI mode."
  fi
  sudo sbctl verify || true
  echo "Binding the TPM to Secure Boot state (PCR 7) and PCR 15 = 0; unlock with the passphrase or a YubiKey:"
  sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto \
    --tpm2-pcrs="7+15:sha256=$pcr15_zero" "$luks_dev"
  echo "Done: the next boot unlocks without a prompt."
}

bad_usage() {
  usage >&2
  exit 64
}

case "${1:-}" in
  backup) [ $# -eq 2 ] || bad_usage; cmd_backup "$2" ;;
  install) [ $# -ge 2 ] && [ $# -le 3 ] || bad_usage; cmd_install "$2" "${3:-amarna}" ;;
  finish) [ $# -eq 1 ] || bad_usage; cmd_finish ;;
  -h | --help) usage ;;
  *) bad_usage ;;
esac
