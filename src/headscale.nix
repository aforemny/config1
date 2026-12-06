{ ... }:
let
  fqdn = "headscale.nomath.org";
  serverUrl = "https://${fqdn}";

  # The source (sealed) ciphertext of the reusable Headscale preauth key that
  # enrols nodes unattended. A preauth key is minted by the *running* server,
  # so it is an imported secret, not an agenix-rekey generated one -- provision
  # it once, after tower is deployed:
  #
  #   # on tower, first time only:
  #   headscale users create aforemny
  #   # one reusable, long-lived key, pre-authorised so no manual node approval:
  #   headscale preauthkeys create --user aforemny --reusable --expiration 8760h
  #   # seal it to the master key (see default.nix) and rekey:
  #   rage -e -r "$(grep -o 'ssh-ed25519 [^"]*' default.nix)" \
  #     -o secrets/nomath.org/headscale-authkey.age   # paste key, then Ctrl-D
  #   agenix rekey
  headscaleAuthKey = ../secrets/nomath.org/headscale-authkey.age;

  # A host that joins *our* Headscale tailnet as a node, and only that. The
  # travel laptop (winmax2) uses `tailnetProfiles` below instead.
  headscaleNode =
    {
      config,
      lib,
      ...
    }:
    let
      # `authKeyFile` + `extraUpFlags` drive the module's `tailscaled-autoconnect`
      # unit, which runs `tailscale up --auth-key=... --login-server=...` on boot
      # (extraUpFlags is applied only when authKeyFile is set). The key is wired
      # the moment its sealed file exists, so the tree stays eval-clean and
      # deployable until it is provisioned; before then, join a node by hand:
      #   tailscale up --login-server=${serverUrl} --auth-key=<key from tower>
      # Either way the membership persists in /var/lib/tailscale across reboots.
      autoEnrol = builtins.pathExists headscaleAuthKey;
    in
    {
      services.tailscale = {
        enable = true;
        extraUpFlags = [ "--login-server=${serverUrl}" ];
        authKeyFile = lib.mkIf autoEnrol config.age.secrets.headscale-authkey.path;
      };
      age.secrets = lib.optionalAttrs autoEnrol {
        headscale-authkey.rekeyFile = headscaleAuthKey;
      };
      # tailscaled's node state + WireGuard keys; losing it forces a re-enrolment.
      state.directories = [ "/var/lib/tailscale" ];
    };

  # The work tailnet (applicative.systems, also a Headscale).
  applicativeServerUrl = "https://headscale.applicative.systems";

  # winmax2, the laptop taken along, on two tailnets, one at a time: home
  # (ours) and applicative. One tailscaled can only be on one tailnet, and two
  # kernel-mode instances clash (routing table 52, firewall chains,
  # 100.100.100.100), so it keeps both logins as Tailscale profiles. Home is
  # the default: `tailnet-default` selects it on every boot (enrolling it with
  # the authkey the first time). Applicative is a manual switch, which lasts
  # until the next reboot:
  #
  #   tailnet               # list the profiles, * marks the active one
  #   tailnet applicative   # switch to work; first time, log in interactively
  #   tailnet home          # back to ours
  #
  # There is deliberately no tailscaled-autoconnect here: on a `Stopped`
  # backend it would push the home authkey into whichever profile is active.
  tailnetProfiles =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      autoEnrol = builtins.pathExists headscaleAuthKey;
      tailscale = lib.getExe config.services.tailscale.package;
      tailnet = pkgs.writeShellApplication {
        name = "tailnet";
        text = ''
          if [ "$(id -u)" -ne 0 ]; then
            exec sudo "$0" "$@"
          fi
          case "''${1-}" in
            "")
              exec ${tailscale} switch --list
              ;;
            home)
              ${tailscale} switch home && exit 0
              ${
                if autoEnrol then
                  ''
                    echo "tailnet: no home profile yet, enrolling" >&2
                    exec ${tailscale} login --nickname=home \
                      --login-server=${serverUrl} \
                      --auth-key=file:${config.age.secrets.headscale-authkey.path}
                  ''
                else
                  ''
                    echo "tailnet: no home profile yet and no authkey provisioned (see src/headscale.nix)" >&2
                    exec ${tailscale} login --nickname=home --login-server=${serverUrl}
                  ''
              }
              ;;
            applicative)
              ${tailscale} switch applicative && exit 0
              echo "tailnet: no applicative profile yet, logging in" >&2
              exec ${tailscale} login --nickname=applicative \
                --login-server=${applicativeServerUrl}
              ;;
            *)
              echo "usage: tailnet [home|applicative]" >&2
              exit 2
              ;;
          esac
        '';
      };
    in
    {
      services.tailscale.enable = true;
      age.secrets = lib.optionalAttrs autoEnrol {
        headscale-authkey.rekeyFile = headscaleAuthKey;
      };
      environment.systemPackages = [ tailnet ];

      systemd.services.tailnet-default = {
        description = "Select the home tailnet, the default Tailscale profile";
        after = [ "tailscaled.service" ];
        wants = [ "tailscaled.service" ];
        # At boot only: not wantedBy tailscaled, and neither restarted nor
        # re-run by a switch, so a deploy never yanks winmax2 off applicative.
        wantedBy = [ "multi-user.target" ];
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          if ${tailscale} switch home; then
            exit 0
          fi
          ${
            if autoEnrol then
              ''
                echo "tailnet-default: no home profile yet, enrolling" >&2
                exec ${tailscale} login --nickname=home \
                  --login-server=${serverUrl} \
                  --auth-key=file:${config.age.secrets.headscale-authkey.path}
              ''
            else
              ''
                echo "tailnet-default: no home profile and no authkey provisioned; run \`tailnet home\`" >&2
              ''
          }
        '';
      };
      # tailscaled's profiles + WireGuard keys; losing it forces re-logins.
      state.directories = [ "/var/lib/tailscale" ];
    };
in
{
  # Self-hosted Tailscale control server. tower is the publicly reachable node
  # among the mesh (its dynamic IPv6 is published as headscale.nomath.org by
  # src/dns.nix), so it runs both the coordination server and an embedded DERP
  # relay: participating hosts point their Tailscale client at it instead of
  # Tailscale's SaaS. Nodes on the same LAN still talk directly, peer-to-peer
  # (WireGuard), and only fall back to tower's relay when no direct path exists.
  systems.tower.modules = [
    # tower is a node of its own tailnet too, so winmax2 can reach it
    # (and, later, the home LAN through it) from anywhere.
    headscaleNode
    (
      { config, lib, ... }:
      let
        # MagicDNS host names become <hostname>.<baseDomain>. Headscale requires
        # base_domain to differ from the server_url's domain, so it gets its own
        # label rather than reusing headscale.nomath.org.
        baseDomain = "ts.nomath.org";
        # Coordination + embedded DERP HTTP, kept on localhost behind nginx.
        # Not 8080 -- radicle-httpd already binds 127.0.0.1:8080 on tower (see
        # radicle.nix), so headscale crash-loops with "address already in use".
        port = 8089;
        # DERP's STUN endpoint, reached directly (UDP, not via nginx).
        stunPort = 3478;
      in
      {
        services.headscale = {
          enable = true;
          # Only nginx (and the host itself) reach the HTTP listener.
          address = "127.0.0.1";
          inherit port;
          settings = {
            server_url = serverUrl;
            dns = {
              magic_dns = true;
              base_domain = baseDomain;
              # Split DNS: resolve <host>.ts.nomath.org via MagicDNS but leave
              # each node's own resolver in charge of everything else -- we do
              # not want Tailscale to replace global DNS (apu is the LAN
              # resolver). Headscale defaults override_local_dns = true, which
              # then asserts a non-empty dns.nameservers.global; turning it off
              # is both what we want and what satisfies that assertion.
              override_local_dns = false;
            };
            # Embedded DERP relay, so a node that cannot open a direct path
            # (typically one that is off-LAN) relays through tower rather than
            # Tailscale's public DERP servers -- tower is the relay among the
            # nodes. The default `derp.urls` (Tailscale's public map) is left in
            # place as an extra fallback; set `settings.derp.urls = [ ]` to make
            # the tailnet depend on tower alone.
            derp.server = {
              enabled = true;
              region_id = 999;
              region_code = "tower";
              region_name = "nomath.org (tower)";
              # IPv6-reachable: tower's public address is IPv6 (apu forwards only
              # 80/443 over IPv4), and `[::]:` binds dual-stack.
              stun_listen_addr = "[::]:${toString stunPort}";
              automatically_add_embedded_derp_region = true;
            };
          };
        };

        # Public control plane + DERP-over-HTTPS. `proxyWebsockets` is required
        # for DERP's long-lived HTTP upgrade connections. HTTP/2 is force-
        # disabled repo-wide (src/nginx-http2-workaround.nix), which also suits
        # DERP (it wants HTTP/1.1).
        services.nginx = {
          enable = true;
          virtualHosts.${fqdn} = {
            forceSSL = true;
            enableACME = true;
            locations."/" = {
              proxyPass = "http://127.0.0.1:${toString port}";
              proxyWebsockets = true;
              recommendedProxySettings = true;
            };
          };
        };

        # 80 for ACME HTTP-01 + the redirect, 443 for the control plane and
        # DERP, UDP 3478 for DERP's STUN. apu already lets the public internet
        # reach tower's stable IID (src/dns.nix wan-inbound-filter).
        networking.firewall.allowedTCPPorts = [
          80
          443
        ];
        networking.firewall.allowedUDPPorts = [ stunPort ];

        # The NixOS module runs the server but does not put the CLI on PATH;
        # it is needed to manage users, preauth keys and nodes (e.g.
        # `headscale users create`, `headscale preauthkeys create`). Same
        # package the service runs, so it talks to the running server over
        # /run/headscale/headscale.sock as root.
        environment.systemPackages = [ config.services.headscale.package ];

        # tower enrols against itself: `tailscale up` must not run before the
        # control server (and nginx in front of it) is up, or a cold boot's
        # first enrolment attempt fails.
        systemd.services.tailscaled-autoconnect = lib.mkIf (config.services.tailscale.authKeyFile != null) {
          after = [
            "headscale.service"
            "nginx.service"
          ];
          wants = [
            "headscale.service"
            "nginx.service"
          ];
        };

        # Published as headscale.nomath.org (tower's dynamic IPv6). src/dns.nix
        # also orders this label's ACME cert after the AAAA record is synced, so
        # the first HTTP-01 validation does not race the record.
        dns.dynamicAAAA = [ "headscale" ];

        # headscale runs as a static `headscale` user with StateDirectory=, so a
        # bare /persist bind-mount self-heals ownership on start. Holds the
        # SQLite control DB and the auto-generated noise + DERP private keys --
        # losing it de-registers every node.
        state.directories = [
          "/var/lib/headscale"
          "/var/lib/acme"
        ];
      }
    )
  ];

  # apostolforemny (the public cloud VM, apostolforemny.de) is a participating
  # node on the tailnet: always-on and publicly reachable, it joins over IPv6
  # (headscale.nomath.org is IPv6-only). To make it an exit node as well, add
  # `--advertise-exit-node` to its extraUpFlags, enable IP forwarding, and
  # approve the route on tower with `headscale nodes ...`.
  systems.apostolforemny.modules = [ headscaleNode ];

  # m1 and x1e stay at home, always on our tailnet.
  systems.m1.modules = [ headscaleNode ];
  systems.x1e.modules = [ headscaleNode ];
  # winmax2 switches between our tailnet and applicative's (see above).
  systems.winmax2.modules = [ tailnetProfiles ];
}
