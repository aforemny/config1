{
  config,
  lib,
  pkgs,
  sources,
  ...
}:
{
  options._agenix-rekey = {
    nixosConfigurations = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.unspecified;
      default = { };
    };
    masterIdentities = lib.mkOption {
      type = lib.types.listOf lib.types.unspecified;
    };
    secretsDir = lib.mkOption {
      type = lib.types.path;
    };
    package = lib.mkOption {
      default =
        let
          allAppNames = [
            "edit-view"
            "generate"
            "rekey"
            "update-masterkeys"
          ];
          allApps = lib.genAttrs allAppNames (
            appName:
            import "${sources.agenix-rekey}/apps/${appName}.nix" {
              nodes = import "${sources.agenix-rekey}/nix/select-nodes.nix" {
                nixosConfigurations = config._agenix-rekey.nixosConfigurations;
                darwinConfigurations = { };
                homeConfigurations = { };
                collectHomeManagerConfigurations = true;
                inherit (pkgs) lib;
              };
              inherit pkgs;
              agePackage = pkgs: pkgs.rage;
              userFlake = {
                outPath = config._outPath;
              };
            }
          );
        in
        pkgs.callPackage "${sources.agenix-rekey}/nix/package.nix" {
          allApps = allApps;
        };
    };
  };
  config = {
    devShell.packages = [
      config._agenix-rekey.package
    ];
    nixosModules.agenix-rekey =
      let
        inherit (config) _agenix-rekey;
      in
      { config, ... }:
      {
        age.rekey = {
          inherit (_agenix-rekey) masterIdentities;
          storageMode = "local";
          localStorageDir = "${_agenix-rekey.secretsDir}/rekeyed/${config.networking.hostName}";
          generatedSecretsDir = "${_agenix-rekey.secretsDir}/generated";
        };
        # On rollback-rootfs hosts the SSH host keys are bind-mounted from
        # /persist (src/ssh.nix), but the agenix activation script runs before
        # that mount is ready on cold boot -- so no identity is found and every
        # secret fails to decrypt. Read the identities straight from /persist,
        # which is mounted early (neededForBoot). Scoped to hosts that actually
        # configure /persist; others keep agenix's /etc/ssh default.
        age.identityPaths = lib.mkIf (config.fileSystems ? "/persist") [
          "/persist/etc/ssh/ssh_host_ed25519_key"
          "/persist/etc/ssh/ssh_host_rsa_key"
        ];
        # A 32-byte AES key rendered as unpadded URL-safe base64 (43 chars, no
        # trailing newline). oauth2-proxy's cookie-secret loader reads the file
        # verbatim and only accepts a raw 16/24/32-byte value or one that
        # decodes via base64.RawURLEncoding to that length -- the stock `base64`
        # generator (standard alphabet, padding, trailing newline) fails both.
        age.generators.aes-cookie-secret =
          { pkgs, ... }:
          "${pkgs.openssl}/bin/openssl rand -base64 32 "
          + "| ${pkgs.coreutils}/bin/tr '+/' '-_' "
          + "| ${pkgs.coreutils}/bin/tr -d '=\\n'";
        # 48-char alphanumeric secret with no trailing newline. Consumers that
        # read the file verbatim and send it over the wire need this: e.g.
        # oauth2-proxy authenticates the OIDC code exchange via HTTP Basic
        # (base64 of `client_id:secret`), and a stray newline in the secret
        # makes Keycloak's Basic parser reject it as invalid_client_credentials.
        # The stock `alnum` (bare `pwgen`) appends a newline, so use this
        # instead wherever the raw file value is compared byte-for-byte.
        age.generators.alnum-nonl =
          { pkgs, ... }:
          "${pkgs.pwgen}/bin/pwgen -s 48 1 | ${pkgs.coreutils}/bin/tr -d '\\n'";
        # Generates an ed25519 SSH key (radicle uses these) and writes the
        # adjacent, comment-stripped public key next to the .age file, so the
        # pubkey can be committed and referenced at eval time.
        age.generators.ssh-ed25519-pub =
          {
            pkgs,
            lib,
            file,
            ...
          }:
          ''
            tmp=$(${pkgs.coreutils}/bin/mktemp -d)
            ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C "" -f "$tmp/key" >/dev/null
            ${pkgs.coreutils}/bin/cut -d' ' -f1,2 "$tmp/key.pub" \
              > ${lib.escapeShellArg (lib.removeSuffix ".age" file + ".pub")}
            ${pkgs.coreutils}/bin/cat "$tmp/key"
            ${pkgs.coreutils}/bin/rm -rf "$tmp"
          '';
        # Generates a WireGuard private key and writes the adjacent public key
        # next to the .age file, so peers can reference it at eval time (see
        # mvpn.nix).
        age.generators.wireguard-key =
          {
            pkgs,
            lib,
            file,
            ...
          }:
          ''
            key=$(${pkgs.wireguard-tools}/bin/wg genkey)
            printf '%s\n' "$key" | ${pkgs.wireguard-tools}/bin/wg pubkey \
              > ${lib.escapeShellArg (lib.removeSuffix ".age" file + ".pub")}
            printf '%s\n' "$key"
          '';
        # Generates a nix binary-cache signing key (`nix key generate-secret`)
        # and writes the adjacent public key -- `<name>:<base64>` from
        # `nix key convert-secret-to-public` -- next to the .age file, so the
        # public half can be committed and referenced at eval time (argunix's
        # `binary_caches.*.public_key` and users' `trusted-public-keys`). The
        # key name is the cache host so the signature id reads `cache.nomath.org`.
        age.generators.nix-cache-key =
          {
            pkgs,
            lib,
            file,
            ...
          }:
          ''
            tmp=$(${pkgs.coreutils}/bin/mktemp -d)
            ${pkgs.nix}/bin/nix --extra-experimental-features nix-command \
              key generate-secret --key-name cache.nomath.org > "$tmp/secret"
            ${pkgs.nix}/bin/nix --extra-experimental-features nix-command \
              key convert-secret-to-public < "$tmp/secret" \
              > ${lib.escapeShellArg (lib.removeSuffix ".age" file + ".pub")}
            ${pkgs.coreutils}/bin/cat "$tmp/secret"
            ${pkgs.coreutils}/bin/rm -rf "$tmp"
          '';
        age.generators.dkim-rsa =
          {
            pkgs,
            lib,
            file,
            ...
          }:
          ''
            tmp=$(${pkgs.coreutils}/bin/mktemp -d)
            ${pkgs.openssl}/bin/openssl genpkey -algorithm RSA \
              -pkeyopt rsa_keygen_bits:2048 -out "$tmp/key.pem" 2>/dev/null
            ${pkgs.coreutils}/bin/printf 'v=DKIM1; k=rsa; p=%s\n' \
              "$(${pkgs.openssl}/bin/openssl pkey -in "$tmp/key.pem" -pubout -outform DER \
                 | ${pkgs.coreutils}/bin/base64 -w0)" \
              > ${lib.escapeShellArg (lib.removeSuffix ".age" file + ".pub")}
            ${pkgs.coreutils}/bin/cat "$tmp/key.pem"
            ${pkgs.coreutils}/bin/rm -rf "$tmp"
          '';
      };
    # agenix-rekey only reads a host's top-level `age.secrets`. Secrets that
    # only a specialisation declares (m1's and winmax2's `aforemny`) were thus
    # never rekeyed -- and since `agenix rekey` deletes every file in
    # rekeyed/<host> it does not track, their files were removed on each run.
    # Hand it every host with its specialisations' secrets merged in: they
    # share the host's key and localStorageDir, so the files it writes are
    # the ones the specialisations look up. (Specialisations as separate
    # nodes would not work: each node's cleanup would delete the other's
    # files in the shared directory.)
    _agenix-rekey.nixosConfigurations = lib.mapAttrs (
      _: system:
      system
      // {
        config = system.config // {
          age = system.config.age // {
            secrets = lib.foldl' (
              secrets: s: secrets // s.configuration.age.secrets
            ) system.config.age.secrets (lib.attrValues (system.config.specialisation or { }));
          };
        };
      }
    ) config.systems;
    _systems.defaultModules = [
      "${sources.agenix}/modules/age.nix"
      (import "${sources.agenix-rekey}/modules/agenix-rekey.nix" pkgs.path)
    ];
  };
}
