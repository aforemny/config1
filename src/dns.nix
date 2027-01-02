{ config, sources, ... }:
let
  zone = "nomath.org";
  towerDynamicA = config.systems.tower.config.dns.dynamicA;
  # Pinned by dnsmasq on apu (src/dnsmasq.nix).
  towerIPv4 = "192.168.1.7";

  # Keeps the `type` rrsets of `labels` pointed at this host's current
  # addresses, and deletes the ones it published earlier whose label is gone.
  # `discover` is a shell snippet that prints the addresses, one per line.
  #
  # Ownership is tracked with an rrset label, `set-hetzner-dns=<owner>`
  # (the host's name): the updater labels every rrset it creates or updates,
  # and deletes only rrsets carrying its own label -- never a record someone
  # else (the declarative hetzner-dns pairing, another host, the console)
  # manages. One list call per run also replaces the per-label lookups, and
  # records are only rewritten when they differ.
  mkUpdater =
    {
      lib,
      pkgs,
      type,
      owner,
      labels,
      discover,
    }:
    lib.getExe (
      pkgs.writeShellApplication {
        name = "set-hetzner-dns-${type}";
        text = ''
          discover() {
            ${discover}
          }
          token="$(cat "$CREDENTIALS_DIRECTORY"/api-key)"
          base="https://api.hetzner.cloud/v1/zones/${zone}/rrsets"
          owner=${lib.escapeShellArg owner}
          api() {
            curl -fsS -H "Authorization: Bearer $token" -H 'Content-Type: application/json' "$@"
          }

          # Every ${type} rrset of the zone, across pages, as one JSON array.
          existing=$(
            page=1
            while [ "$page" != null ]; do
              response=$(api "$base?type=${type}&per_page=100&page=$page")
              printf '%s\n' "$response" | jq '.rrsets'
              page=$(printf '%s' "$response" | jq '.meta.pagination.next_page')
            done | jq -s 'add // []'
          )

          # An array, as shellcheck rejects a loop over a single literal word
          # (SC2043), e.g. winmax2's only label.
          labels=(${lib.escapeShellArgs labels})

          if [ "''${#labels[@]}" -gt 0 ]; then
            # Current addresses as a JSON array of { value: ... }. A failing
            # discover fails the pipeline, and with it the script.
            addrs=$(
              discover |
              jq -R |
              jq -s 'map({ value: sub("/.*"; "") }) | sort_by(.value)'
            )
            addr_list=$(printf '%s' "$addrs" | jq -r 'map(.value) | join(", ")')
            if [ "$(printf '%s' "$addrs" | jq 'length')" -eq 0 ]; then
              echo "set-hetzner-dns: no ${type} address found; refusing to publish empty rrset" >&2
              exit 1
            fi
            echo "set-hetzner-dns: current ${type}: $addr_list"

            for name in "''${labels[@]}"; do
              rrset=$(printf '%s' "$existing" | jq --arg name "$name" '.[] | select(.name == $name)')
              if [ -z "$rrset" ]; then
                # Low TTL because the address is dynamic.
                api -o /dev/null --data "$(
                  jq -n --arg name "$name" --arg owner "$owner" --argjson records "$addrs" \
                    '{ name: $name, type: "${type}", ttl: 60, records: $records,
                       labels: { "set-hetzner-dns": $owner } }'
                )" "$base"
                echo "set-hetzner-dns: created $name.${zone} ${type} -> $addr_list (ttl 60)"
                continue
              fi
              if [ "$(printf '%s' "$rrset" | jq -c '[.records[].value] | sort')" != \
                   "$(printf '%s' "$addrs" | jq -c 'map(.value)')" ]; then
                api -o /dev/null --data "$(jq -n --argjson records "$addrs" '{ records: $records }')" \
                  "$base/$name/${type}/actions/set_records"
                echo "set-hetzner-dns: updated $name.${zone} ${type} -> $addr_list"
              fi
              # Claim rrsets created before labels were used (or by hand).
              if [ "$(printf '%s' "$rrset" | jq -r '.labels["set-hetzner-dns"] // ""')" != "$owner" ]; then
                api -o /dev/null -X PUT --data "$(
                  printf '%s' "$rrset" | jq --arg owner "$owner" '{ labels: (.labels + { "set-hetzner-dns": $owner }) }'
                )" "$base/$name/${type}"
                echo "set-hetzner-dns: labelled $name.${zone} ${type} set-hetzner-dns=$owner"
              fi
            done
          fi

          # Delete this host's rrsets whose label is no longer declared.
          wanted=$(printf '%s\n' "''${labels[@]}" | jq -R | jq -s 'map(select(. != ""))')
          stale=$(
            printf '%s' "$existing" |
            jq -r --arg owner "$owner" --argjson wanted "$wanted" \
              '.[] | select(.labels["set-hetzner-dns"] == $owner)
                   | select(.name as $n | $wanted | index($n) | not) | .name'
          )
          for name in $stale; do
            api -o /dev/null -X DELETE "$base/$name/${type}"
            echo "set-hetzner-dns: deleted $name.${zone} ${type} (no longer declared)"
          done
        '';
        runtimeInputs = with pkgs; [
          coreutils
          curl
          gawk
          gnugrep
          iproute2
          jq
        ];
        inheritPath = false;
        bashOptions = [
          "errexit"
          "noglob"
          "nounset"
          "pipefail"
        ];
      }
    );

  # oneshot, so that units ordered after it wait for the records. Restart is
  # a fallback for a failed run (e.g. the API is unreachable), so the next try
  # does not wait for the next timer tick.
  updaterService = hetznerApiKey: script: {
    serviceConfig.Type = "oneshot";
    serviceConfig.Restart = "on-failure";
    serviceConfig.RestartSec = "10s";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig.LoadCredential = [ "api-key:${hetznerApiKey}" ];
    environment.CREDENTIALS_DIRECTORY = "%d";
    inherit script;
  };

  minutely = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "minutely";
      Unit = "set-hetzner-dns.service";
    };
  };

  # Keeps the host's dynamicAAAA labels pointed at its current global IPv6
  # address.
  dynamicAAAA =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    # Not conditional on any labels being declared: with none left, the
    # updater still has to delete the rrsets it published before.
    {
      systemd.services = {
        set-hetzner-dns = updaterService config.age.secrets.hetzner-api-key.path (mkUpdater {
          inherit lib pkgs;
          type = "AAAA";
          owner = config.networking.hostName;
          labels = config.dns.dynamicAAAA;
          # The WAN interface is determined dynamically from the default
          # IPv6 route rather than hardcoded: the USB WiFi adapter is
          # renamed by the kernel (e.g. wlp5s0u1i2 -> wlp0s29u1u2i2) when
          # it is moved to a different port, which would otherwise break
          # this updater.
          #
          # At boot network-online.target is reached on IPv4 alone, before
          # SLAAC has installed the route and address, so wait up to 60s for
          # them (a tentative address is still in DAD, so it does not count).
          discover = ''
            for _ in $(seq 60); do
              interface=$(
                ip -6 route show default |
                awk '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }'
              )
              if [ -n "$interface" ]; then
                addrs=$(
                  ip -6 addr show "$interface" |
                    grep -i global |
                    grep -Pv 'temporary|deprecated|tentative' |
                    awk '{print $2}' || true
                )
                if [ -n "$addrs" ]; then
                  printf '%s\n' "$addrs"
                  exit 0
                fi
              fi
              sleep 1
            done
            echo "no global IPv6 address on the default route's interface after 60s" >&2
            exit 1
          '';
        });
      }
      # Let's Encrypt validates over DNS, so a certificate ordered before its
      # label's AAAA record exists fails (and the failure is cached for a
      # while). Order each label's certificate after the records are synced.
      // lib.listToAttrs (
        map (label: {
          name = "acme-order-renew-${label}.${zone}";
          value = {
            wants = [ "set-hetzner-dns.service" ];
            after = [ "set-hetzner-dns.service" ];
          };
        }) (lib.filter (label: config.security.acme.certs ? "${label}.${zone}") config.dns.dynamicAAAA)
      );
      systemd.timers.set-hetzner-dns = minutely;
    };
in
{
  # Declared on every host; a service that needs a public hostname adds its
  # label here, and the updater below (on tower) collects them via the module
  # system. See e.g. radicle.nix and minecraft-server.nix.
  nixosModules.dns =
    { lib, ... }:
    {
      options.dns.dynamicAAAA = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "radicle" ];
        description = ''
          Labels (relative to the nomath.org zone) whose AAAA record should be
          kept in sync with this host's current global IPv6 address.
        '';
      };
      options.dns.dynamicA = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "knot" ];
        description = ''
          Labels (relative to the nomath.org zone) whose A record should point
          at apu's public IPv4 address. Only tower's are published, since apu
          forwards ports to tower alone (see systems.apu.modules below). Most
          services stay IPv6-only; this is for those whose peers cannot reach
          IPv6, such as atproto relays.
        '';
      };
    };

  systems.tower.modules = [
    # Static DNS records provisioned declaratively via the declarative-runtime
    # hetzner-dns pairing (run-once OpenTofu against the Hetzner Cloud DNS API).
    # This COMPLEMENTS -- it does not replace -- the set-hetzner-dns updater
    # below: that updater keeps the *dynamic* per-host AAAA records in sync with
    # this box's rotating SLAAC address on a minutely timer, which a
    # build-time-rendered, run-once reconciler fundamentally cannot express.
    # Services declare their own static records under
    # services.hetzner-dns.runtime.{zone_rrsets,zone_records} (see src/maddy.nix).
    "${sources.declarative-runtime}/services/hetzner-dns/module.nix"
    (
      { config, ... }:
      {
        # Hetzner Cloud API token (DNS scope) for the nomath.org project; also
        # read by set-hetzner-dns below.
        age.secrets.hetzner-api-key.rekeyFile = ../secrets/nomath.org/hetzner-api-key.age;
        services.hetzner-dns.runtime = {
          enable = true;
          tokenFile = config.age.secrets.hetzner-api-key.path;
        };
        environment.persistence."/persist".directories = [
          {
            directory = "/var/lib/declarative-hetzner-dns";
            user = "declarative-hetzner-dns";
            group = "declarative-hetzner-dns";
            mode = "0700";
          }
        ];
        # Not inferred by features/persistence.nix (no StateDirectory=).
        systemd.services.declarative-hetzner-dns.unitConfig.RequiresMountsFor = [
          "/var/lib/declarative-hetzner-dns"
        ];
      }
    )
    dynamicAAAA
    (
      { config, lib, ... }:
      lib.mkIf (config.dns.dynamicA != [ ]) {
        # Connections to an unknown name, or to the bare IPv4 address that
        # every scanner sweeps, get no site: an empty reply on 80, and no
        # TLS handshake on 443.
        services.nginx.virtualHosts."_" = {
          default = true;
          rejectSSL = true;
          locations."/".return = "444";
        };
      }
    )
  ];

  systems.apu.modules = [
    (
      {
        config,
        lib,
        pkgs,
        ...
      }:
      lib.mkMerge [
        (lib.mkIf (towerDynamicA != [ ]) {
          # IPv4 has one public address, on ppp0, so tower's IPv4-facing names
          # point here and their ports go on to tower. Only HTTP(S): 80 for the
          # redirect and ACME, 443 for the sites. SSH and the rest stay IPv6.
          networking.nat.forwardPorts =
            map
              (port: {
                proto = "tcp";
                sourcePort = port;
                destination = "${towerIPv4}:${toString port}";
              })
              [
                80
                443
              ];
        })
        # Unconditional (see dynamicAAAA): with no A labels left, the updater
        # still deletes the rrsets it published before.
        {
          age.secrets.hetzner-api-key.rekeyFile = ../secrets/nomath.org/hetzner-api-key.age;
          systemd.services.set-hetzner-dns =
            updaterService config.age.secrets.hetzner-api-key.path
              (mkUpdater {
                inherit lib pkgs;
                type = "A";
                owner = config.networking.hostName;
                labels = towerDynamicA;
                discover = "ip -4 addr show dev ppp0 scope global | awk '$1 == \"inet\" {print $2}'";
              });
          systemd.timers.set-hetzner-dns = minutely;
        }
      ]
    )
    {
      networking.nftables.tables.wan-inbound-filter = {
        family = "ip6";
        content = ''
          chain forward {
            type filter hook forward priority filter; policy accept;

            # Replies to connections a client itself opened.
            iifname "ppp0" ct state { established, related } accept

            # Exception: tower is reachable from the public internet.
            # The delegated /56 rotates daily, so match tower by its
            # stable interface identifier (low 64 bits) only, which is
            # independent of the current prefix. tower pins this IID
            # (= lib.mkIPv6 _ "tower" "lan") on its side; see
            # systems/tower.nix.
            iifname "ppp0" ip6 daddr & ::ffff:ffff:ffff:ffff == ::be5f:f4ff:fe02:536e accept

            # winmax2, for its Minecraft server only (see
            # minecraft-server.nix). Matched like tower, by the IID it pins
            # (= lib.mkIPv6 _ "winmax2" "lan"; see systems/winmax2.nix).
            iifname "ppp0" ip6 daddr & ::ffff:ffff:ffff:ffff == ::f535:8286:d121:df76 tcp dport 25565 accept

            # Everything else new from the WAN: no other client behind
            # apu is reachable from the public internet.
            iifname "ppp0" drop
          }
        '';
      };
    }
  ];

  # winmax2 publishes its own labels (mc2), which apu lets through to it (see
  # wan-inbound-filter above).
  systems.winmax2.modules = [
    {
      age.secrets.hetzner-api-key.rekeyFile = ../secrets/nomath.org/hetzner-api-key.age;
    }
    dynamicAAAA
  ];
}
