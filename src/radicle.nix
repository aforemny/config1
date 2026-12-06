{
  # Client tooling (`rad`, `radicle-node`, `git-remote-rad`) on every graphical
  # machine, so personal identities can publish/clone against the seed.
  nixosModules.radicle =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    lib.mkIf (config.tags.graphical or false) {
      # No fixed release yet, and it needs a breaking protocol change. Node
      # traffic is unencrypted and Node IDs can be spoofed, which exposes private
      # repositories, so publish public ones only. See
      # https://radicle.dev/2026/09/23/disclosure-of-vulnerability-in-network-protocol
      nixpkgs.config.permittedInsecurePackages = [ "radicle-node-1.10.3" ];
      environment.systemPackages = with pkgs; [
        radicle-node
        # Hydra builds nothing that depends on an insecure package, so this is
        # built here on every update, and its unit tests assert wall-clock
        # limits (500 ms, 5 s) that fail when the machine is busy building.
        (radicle-desktop.overrideAttrs { doCheck = false; })
      ];
    };

  # The Radicle identity and node state. Not gated on `tags.graphical`: the
  # headless anonymous container (src/users/anonymous.nix) runs a node too and
  # reuses this to keep its pseudonymous identity. Users who never use Radicle
  # just get an empty persisted dir.
  homeManagerModules.radicle = {
    state.directories = [ ".radicle" ];
  };

  # Seed node + HTTP gateway + web explorer, scoped to tower.
  systems.tower.modules = [
    (
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        fqdn = "radicle.nomath.org";
        # Static SPA pointed at our own seed's HTTP API.
        explorer = pkgs.radicle-explorer.withConfig {
          preferredSeeds = [
            {
              hostname = fqdn;
              port = 443;
              scheme = "https";
            }
          ];
        };
      in
      {
        # Node identity: the private key is generated and rekeyed via
        # agenix-rekey using the shared `ssh-ed25519-pub` generator (defined in
        # agenix-rekey.nix), which also writes the committed public key
        # referenced below. Rotate with `agenix generate -f radicle-node-key`.
        age.secrets.radicle-node-key.generator.script = "ssh-ed25519-pub";

        # See the note on nixosModules.radicle above.
        nixpkgs.config.permittedInsecurePackages = [ "radicle-node-1.10.3" ];

        services.radicle = {
          enable = true;
          privateKey = config.age.secrets.radicle-node-key.path;
          publicKey = lib.fileContents ../secrets/generated/radicle-node-key.pub;
          node.openFirewall = true;
          # nginx is configured manually below (the explorer owns `/`, the API is
          # mounted under `/api`), so `httpd.nginx` stays null and we set the
          # public node identity it would otherwise derive ourselves.
          settings.node = {
            alias = fqdn;
            externalAddresses = [ "${fqdn}:8776" ];
          };
          httpd.enable = true;
        };

        services.nginx = {
          enable = true;
          virtualHosts.${fqdn} = {
            forceSSL = true;
            enableACME = true;
            # Radicle Explorer single-page app.
            root = explorer;
            locations."/".tryFiles = "$uri $uri/ /index.html";
            # radicle-httpd JSON API: the explorer and external clients call
            # https://${fqdn}/api/v1/... (no trailing slash on proxyPass so the
            # `/api` prefix is preserved for the daemon).
            locations."/api/" = {
              proxyPass = "http://127.0.0.1:8080";
              recommendedProxySettings = true;
            };
            # radicle-httpd raw blob endpoint, used by the explorer for README
            # images, "view raw" links, etc.: https://${fqdn}/raw/<rid>/<sha>/<path>
            locations."/raw/" = {
              proxyPass = "http://127.0.0.1:8080";
              recommendedProxySettings = true;
            };
            # Git smart-HTTP clone/fetch: `git clone https://${fqdn}/<rid>.git`.
            # radicle-httpd merges this router at the root (`/<rid>.git/...`,
            # not under /api), so without this it would hit the Explorer SPA
            # above and git would get HTML back ("not a git repository"). The
            # rid is the first path segment and always ends in `.git`, so this
            # regex can't shadow the SPA, /api or /raw. http/1.1 + no buffering
            # lets large packs stream (http/2 is force-disabled repo-wide).
            locations."~ ^/[^/]+\\.git(/.*)?$" = {
              proxyPass = "http://127.0.0.1:8080";
              recommendedProxySettings = true;
              extraConfig = ''
                proxy_http_version 1.1;
                proxy_buffering off;
                proxy_request_buffering off;
              '';
            };
          };
        };

        networking.firewall.allowedTCPPorts = [
          80
          443
        ];

        # Published as radicle.nomath.org by src/dns.nix.
        dns.dynamicAAAA = [ "radicle" ];

        state.directories = [
          "/var/lib/radicle"
          "/var/lib/acme"
        ];
      }
    )
  ];
}
