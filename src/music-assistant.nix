{
  # Music Assistant on tower, integrated with Home Assistant (src/home-assistant.nix).
  #
  # Music Assistant (MA) is the music server; its UI is at
  # https://ma.nomath.org, behind oauth2-proxy (Keycloak group `admins`)
  # and MA's own login. Speakers on the LAN -- e.g. the Sonocotta Louder
  # ESP32-S3 Plus running src/esphome-louder-esp32-s3-plus.nix -- play over
  # Sendspin, MA's native protocol (provider built in): MA finds them over
  # mDNS and connects to them, or they connect to its port 8927. iPhones
  # cast to them over AirPlay through MA's AirPlay Receiver plugin (below),
  # which advertises one receiver per MA player. The same
  # ESPHome device also joins Home Assistant through the ESPHome integration,
  # for announcements and its sensors/EQ controls.
  #
  # Neither side has YAML for this; wire it once in the UIs after deploy:
  #   * MA (https://ma.nomath.org): log in as aforemny (seeded below; the
  #     password is in secrets/generated/music-assistant-admin-password.age),
  #     then under Settings -> Providers add "Home Assistant" (URL http://127.0.0.1:8123,
  #     authenticate) and "Open Subsonic Media Server Library" (Base URL
  #     https://music.nomath.org, port 443, aforemny with the Subsonic API
  #     password set in Funkwhale under Settings -> Subsonic API password;
  #     if login fails, enable "legacy auth"), or "Filesystem (local disk)" with path
  #     /srv/media/library/music for the files themselves. The Sendspin
  #     player appears by itself. Under
  #     Settings -> Core -> Streams, set the published IP to tower's LAN
  #     address if MA guesses a wrong one. Under Settings -> Providers add
  #     "AirPlay Receiver" and pick the players it should advertise; they then
  #     show up in the iPhone's AirPlay menu.
  #   * HA: Settings -> Devices & services -> Add integration -> ESPHome
  #     (the speaker's address, port 6053), and -> Music Assistant
  #     (http://127.0.0.1:8095). The latter exposes MA's players to HA and
  #     makes HA's media-player/Assist actions play through MA.
  systems.tower.modules = [
    (
      { config, pkgs, ... }:
      let
        fqdn = "ma.nomath.org";
        port = 8095; # MA web UI / API
      in
      {
        services.music-assistant = {
          enable = true;
          # Not `hass_players`: it would list the ESPHome speaker a second
          # time, as its Home Assistant media player.
          providers = [
            "hass"
            # Funkwhale's library (src/funkwhale.nix), over its Subsonic API.
            "opensubsonic"
            # The same library's files directly (see below).
            "filesystem_local"
            # AirPlay receiver (alpha): one shairport-sync per MA player,
            # announced through avahi (the module enables it and puts
            # shairport-sync on the unit's PATH). nixpkgs' shairport-sync has
            # no AirPlay 2, so it is classic AirPlay, which iOS still casts
            # audio to.
            "airplay_receiver"
          ];
        };

        # Read the music library (/srv/media/library/music, group
        # `transmission`, 0770; see src/funkwhale.nix and src/servarr.nix). A
        # supplementary group is enough, as the unit does not run
        # PrivateUsers=; DynamicUser='s ProtectSystem=strict keeps it read-only.
        systemd.services.music-assistant.serviceConfig.SupplementaryGroups = [ "transmission" ];

        # Seed the admin user, as MA's first-run setup page would: POST /setup
        # creates it (a no-op once any user exists -- so a later password
        # change in the UI sticks), then mark onboarding done so the UI skips
        # its wizard.
        age.secrets.music-assistant-admin-password.generator.script = "alnum";
        systemd.services.music-assistant-admin = {
          description = "Create the Music Assistant admin user";
          after = [ "music-assistant.service" ];
          bindsTo = [ "music-assistant.service" ];
          wantedBy = [ "music-assistant.service" ];
          path = [
            pkgs.curl
            pkgs.jq
          ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            DynamicUser = true;
            LoadCredential = [ "password:${config.age.secrets.music-assistant-admin-password.path}" ];
          };
          script = ''
            url=http://127.0.0.1:${toString port}
            until curl -sfo /dev/null "$url/info"; do sleep 1; done
            response=$(jq -n --rawfile password "$CREDENTIALS_DIRECTORY/password" \
                '{username: "aforemny", password: ($password | rtrimstr("\n"))}' |
              curl -s -H 'Content-Type: application/json' --data-binary @- "$url/setup")
            if [ "$(jq -r .success <<<"$response")" = true ]; then
              jq '{command: "config/onboard_complete", message_id: "seed"}' -n |
                curl -sf -H 'Content-Type: application/json' \
                  -H "Authorization: Bearer $(jq -r .token <<<"$response")" \
                  --data-binary @- "$url/api" >/dev/null
            elif [ "$(jq -r .error <<<"$response")" != "Setup already completed" ]; then
              echo "setup failed: $response" >&2
              exit 1
            fi
          '';
        };

        # systemd-resolved also answers mDNS and claims tower.local, which
        # makes avahi (needed by the AirPlay receiver) see a conflict and
        # rename itself; the iPhone then cannot resolve the receiver. Leave
        # mDNS to avahi alone (as on m1, src/uxplay.nix).
        services.resolved.settings.Resolve.MulticastDNS = false;

        # From the LAN (apu's 192.168.1.0/24, src/lan.nix) only, as tower is
        # public over IPv6: the HTTP stream port (8097), Sendspin (8927), and
        # mDNS, for MA to discover the speakers and to announce its AirPlay
        # receivers. The UI port (8095) stays closed and is reached through
        # nginx. AirPlay: MA gives each receiver a fixed RTSP port in
        # 7000-7999 (hashed from the player id); shairport-sync's audio,
        # control and timing ports start at its default udp_port_base, 6001.
        # Link-local too, which AirPlay over IPv6 uses.
        networking.firewall.extraInputRules = ''
          ip saddr 192.168.1.0/24 tcp dport { 8097, 8927, 7000-7999 } accept
          ip saddr 192.168.1.0/24 udp dport { 5353, 6001-6100 } accept
          ip6 saddr fe80::/10 tcp dport 7000-7999 accept
          ip6 saddr fe80::/10 udp dport { 5353, 6001-6100 } accept
        '';

        services.home-assistant.extraComponents = [
          "esphome"
          "music_assistant"
        ];

        services.nginx = {
          enable = true;
          virtualHosts.${fqdn} = {
            forceSSL = true;
            enableACME = true;
            locations."/" = {
              proxyPass = "http://127.0.0.1:${toString port}";
              proxyWebsockets = true; # the MA frontend talks over a websocket
              recommendedProxySettings = true;
            };
          };
        };

        services.oauth2-proxy.nginx.virtualHosts.${fqdn}.allowed_groups = [ "admins" ];

        dns.dynamicAAAA = [ "ma" ];

        # DynamicUser service: its state lives under /var/lib/private (see
        # CLAUDE.md, Persistence).
        state.directories = [
          "/var/lib/private/music-assistant"
          "/var/lib/acme" # nginx TLS certificates
        ];
      }
    )
  ];
}
