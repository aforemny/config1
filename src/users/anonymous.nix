{ config, sources, ... }:
let
  inherit (config) nixosModules;
in
{
  # An anonymous account, for a Radicle identity that must not be linked to
  # aforemny. It lives in a container on x1e, not on the host, and shares
  # aforemny's login password and nothing else: the container gets the
  # generic home-manager modules, but neither aforemny's NixOS user nor his
  # users.aforemny.modules (identity, keys, accounts).
  #
  # Log in with `machinectl login anonymous`, or from root with
  # `machinectl shell anonymous@anonymous`.
  systems.x1e.modules = [
    (
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        persist = "/persist/containers/anonymous";
        hostAddress = "10.233.1.1";
        localAddress = "10.233.1.2";
        socks = "${hostAddress}:9050";
      in
      {
        containers.anonymous = {
          autoStart = true;
          # Its only way out is the host's Tor (below): no NAT, and the host
          # drops anything it would forward.
          privateNetwork = true;
          inherit hostAddress localAddress;
          bindMounts = {
            # Only the password hash, not the rest of /run/agenix.
            "/run/hashed-password" = {
              hostPath = config.age.secrets.aforemny-hashed-password.path;
              isReadOnly = true;
            };
            # The container's root lives on the host's rootfs and is wiped
            # with it; this is what it keeps (see `state` below).
            "/persist" = {
              hostPath = persist;
              isReadOnly = false;
            };
          };
          config = {
            imports = [
              nixosModules.homeManager
              nixosModules.jujutsu
              nixosModules.persistence
              nixosModules.state
              "${sources.impermanence}/nixos.nix"
            ];
            environment.persistence."/persist" = { };
            # The host's, with its overlays and permitted insecure packages.
            nixpkgs.pkgs = pkgs;
            system.stateVersion = "26.05";
            users.mutableUsers = false;
            # The container's root has no password: only the host's root
            # reaches it (`machinectl shell anonymous`).
            users.allowNoPasswordLogin = true;
            users.users.anonymous = {
              # The container shares the host's uids; 1000 is aforemny there.
              uid = 1001;
              isNormalUser = true;
              hashedPasswordFile = "/run/hashed-password";
            };
            # Only the Radicle identity and node state, not what the shared
            # modules persist (shell history, ~/.gnupg, ~/.ssh, ...).
            home-manager.users.anonymous.state = {
              directories = lib.mkForce [ ".radicle" ];
              files = lib.mkForce [ ];
            };
            environment.systemPackages = [
              # `rad node start` runs `radicle-node` from PATH. Point the
              # node at Tor on every start: ~/.radicle/config.json is written
              # by `rad auth` and stays the user's to edit.
              (lib.hiPrio (
                pkgs.writeShellApplication {
                  name = "radicle-node";
                  runtimeInputs = [ pkgs.jq ];
                  text = ''
                    config=''${RAD_HOME:-$HOME/.radicle}/config.json
                    if [ -e "$config" ]; then
                      jq --arg proxy ${socks} \
                        '.node.proxy = $proxy | .node.onion = { mode: "forward" }' \
                        "$config" >"$config.tmp"
                      mv "$config.tmp" "$config"
                    fi
                    exec ${pkgs.radicle-node}/bin/radicle-node "$@"
                  '';
                }
              ))
              pkgs.radicle-node
            ];
            # `torsocks <cmd>` for anything else that should get out.
            services.tor.torsocks = {
              enable = true;
              server = socks;
            };
          };
        };
        # SOCKS for the container only. Not for the host's users: sharing
        # circuits or guards with them would link the two.
        services.tor = {
          enable = true;
          client = {
            enable = true;
            # ve-anonymous only exists while the container runs, too late for
            # Tor to bind to hostAddress; the firewall and SocksPolicy limit
            # 0.0.0.0 instead.
            socksListenAddress = {
              addr = "0.0.0.0";
              port = 9050;
              IsolateDestAddr = true;
            };
          };
          settings.SocksPolicy = [
            "accept ${localAddress}"
            "reject *"
          ];
        };
        networking.firewall.interfaces."ve-anonymous".allowedTCPPorts = [ 9050 ];
        networking.nftables.tables.anonymous = {
          family = "inet";
          content = ''
            chain forward {
              type filter hook forward priority filter; policy accept;
              iifname "ve-anonymous" drop
              oifname "ve-anonymous" drop
            }
          '';
        };
        # Guard nodes; new ones on every boot would stand out.
        state.directories = [ "/var/lib/tor" ];
        systemd.tmpfiles.rules = [
          "d ${persist} 0700 root root -"
          # Keep the host's users out of the container's files.
          "d /var/lib/nixos-containers 0700 root root -"
        ];
      }
    )
  ];
}
