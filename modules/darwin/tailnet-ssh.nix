{
  config,
  host,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nomos.darwin.tailnetSsh;
  port = 22022;

  authorizedKeys = pkgs.writeText "tailnet-ssh-authorized-keys" (
    lib.concatMapStrings (key: key + "\n") cfg.authorizedKeys
  );

  # Separate from macOS Remote Login (keep that off): Remote Login's launchd
  # socket listens on every interface regardless of ListenAddress.
  sshdConfig = pkgs.writeText "sshd_config.tailnet" ''
    Port ${toString port}
    ListenAddress 127.0.0.1
    PidFile none
    AuthenticationMethods publickey
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    PermitRootLogin no
    AllowUsers ${host.user}
    DisableForwarding yes
    AuthorizedKeysFile none
    AuthorizedKeysCommand /bin/cat ${authorizedKeys}
    AuthorizedKeysCommandUser _sshd
  '';
in
{
  options.nomos.darwin.tailnetSsh = {
    enable = lib.mkEnableOption ''
      a tailnet-only OpenSSH server on 127.0.0.1:${toString port}. The
      Standalone Tailscale app cannot be a Tailscale SSH server, so publish
      it once with the app CLI:
      `/Applications/Tailscale.app/Contents/MacOS/Tailscale serve --bg --tcp=22 tcp://127.0.0.1:${toString port}`
    '';

    authorizedKeys = lib.mkOption {
      type = lib.types.nonEmptyListOf lib.types.str;
      description = "Public keys allowed to log in as the primary user; ~/.ssh/authorized_keys is ignored.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.nomos.tailscale.mode != "off";
        message = "nomos.darwin.tailnetSsh requires nomos.tailscale.mode to publish the listener.";
      }
    ];

    launchd.daemons.tailnet-sshd.serviceConfig = {
      ProgramArguments = [
        "/usr/sbin/sshd"
        "-D"
        "-f"
        "${sshdConfig}"
      ];
      KeepAlive = true;
      RunAtLoad = true;
    };
  };
}
