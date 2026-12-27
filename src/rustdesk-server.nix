{
  # Self-hosted RustDesk ID/rendezvous (hbbs) and relay (hbbr) server. Clients
  # set "ID server" and "Relay server" to rustdesk.nomath.org and "Key" to the
  # contents of /var/lib/private/rustdesk/id_ed25519.pub on tower.
  systems.tower.modules = [
    (
      { lib, ... }:
      let
        fqdn = "rustdesk.nomath.org";
      in
      {
        services.rustdesk-server = {
          enable = true;
          # TCP 21115-21119, UDP 21116. tower is reachable from the internet
          # over IPv6 only (apu forwards no IPv4 ports for this).
          openFirewall = true;
          signal.relayHosts = [ fqdn ];
          # Only clients that have the server's public key may use it.
          signal.extraArgs = [
            "-k"
            "_"
          ];
          relay.extraArgs = [
            "-k"
            "_"
          ];
        };

        # Both daemons share the state dir; hbbs creates the key pair on
        # first start, so don't let hbbr race it and make a second one.
        systemd.services.rustdesk-relay = {
          after = [ "rustdesk-signal.service" ];
          wants = [ "rustdesk-signal.service" ];
        };

        # Published as rustdesk.nomath.org by src/dns.nix.
        dns.dynamicAAAA = [ "rustdesk" ];

        # The server key pair (id_ed25519{,.pub}): losing it on the rootfs
        # rollback would make every client reject the server. DynamicUser, so
        # persist the private path (see CLAUDE.md, *Persistence*).
        state.directories = [ "/var/lib/private/rustdesk" ];
      }
    )
  ];
}
