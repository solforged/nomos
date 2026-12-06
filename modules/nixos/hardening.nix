{ lib, pkgs, ... }:
let
  # Network protocols and filesystems with a history of kernel bugs and no
  # use here. `install … false` also refuses an explicit modprobe, which a
  # plain blacklist (alias autoload only) doesn't.
  disabledModules = [
    "sctp"
    "rds"
    "tipc"
    "n_hdlc"
    "ax25"
    "netrom"
    "rose"
    "x25"
    "atm"
    "cramfs"
    "freevxfs"
    "jffs2"
    "hfs"
    "vivid"
  ];
in
{
  # kexec would let root swap in an unsigned kernel past Secure Boot; also
  # turns off hibernation, which nothing uses.
  security.protectKernelImage = true;

  boot.extraModprobeConfig = lib.concatMapStrings (m: ''
    install ${m} ${pkgs.coreutils}/bin/false
  '') disabledModules;

  # A crash in a password manager or ssh-agent would otherwise leave its
  # memory on disk. The journal still records each crash and its stack.
  systemd.coredump.settings.Coredump.Storage = "none";

  boot.kernel.sysctl = {
    # No dumps of setuid processes, which may hold root's secrets.
    "fs.suid_dumpable" = 0;
    # Hide kernel addresses from root too (1 hides them only from users).
    "kernel.kptr_restrict" = 2;
    "net.core.bpf_jit_harden" = 2;
    # Line disciplines load only for root, closing a path to old tty bugs.
    "dev.tty.ldisc_autoload" = 0;
    # Extend the sticky-directory rules to group-writable directories.
    "fs.protected_fifos" = 2;
    "fs.protected_regular" = 2;

    # Redirects let anyone on the LAN reroute traffic; a workstation never
    # needs them. Reverse-path filtering is the nftables firewall's job.
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv4.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.secure_redirects" = 0;
    "net.ipv4.conf.default.secure_redirects" = 0;
    "net.ipv4.conf.all.send_redirects" = 0;
    "net.ipv4.conf.default.send_redirects" = 0;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.accept_source_route" = 0;
    "net.ipv6.conf.all.accept_source_route" = 0;
  };
}
