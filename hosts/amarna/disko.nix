{
  disko.devices = {
    disk.main = {
      type = "disk";
      # Confirm with `ls -l /dev/disk/by-id/nvme-*` on the live ISO before
      # running disko; GPT partlabels keep runtime mounts stable after install.
      device = "/dev/nvme0n1";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            size = "100%";
            # Formatted by `provision install`, which writes the passphrase
            # file on the installer's tmpfs, then enrolls YubiKeys and a
            # recovery key; `provision finish` adds TPM2 (docs/secure-boot.md).
            content = {
              type = "luks";
              name = "cryptroot";
              passwordFile = "/tmp/luks-passphrase";
              settings = {
                # TRIM reaches the SSD (it reveals which blocks are free, not
                # their contents); bypassing dm-crypt's workqueues suits NVMe.
                allowDiscards = true;
                bypassWorkqueues = true;
                # Measure the volume key into PCR 15 once unlocked, so a TPM
                # policy bound to PCR 15 = 0 can't be replayed by a swapped-in
                # root filesystem. Measuring turns off systemd's token
                # plugins, which would otherwise find the TPM token unasked,
                # so name the TPM; without a token it falls back to the
                # passphrase.
                crypttabExtraOpts = [
                  "tpm2-measure-pcr=yes"
                  "tpm2-device=auto"
                ];
              };
              content = {
                type = "btrfs";
                extraArgs = [ "-f" ];
                subvolumes = {
                  "@" = {
                    mountpoint = "/";
                    mountOptions = [
                      "compress=zstd"
                      "noatime"
                    ];
                  };
                  "@home" = {
                    mountpoint = "/home";
                    mountOptions = [
                      "compress=zstd"
                      "noatime"
                    ];
                  };
                  "@nix" = {
                    mountpoint = "/nix";
                    mountOptions = [
                      "compress=zstd"
                      "noatime"
                    ];
                  };
                  "@log" = {
                    mountpoint = "/var/log";
                    mountOptions = [
                      "compress=zstd"
                      "noatime"
                    ];
                  };
                };
              };
            };
          };
        };
      };
    };
  };
}
