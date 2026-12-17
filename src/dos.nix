{ config, sources, ... }:
let
  inherit (config) _configurationRevision;
in
{
  # Deutschland-OS: NixOS modules implementing BSI Grundschutz++ requirements
  # (https://github.com/applicative-systems/dos). Every host gets the
  # `konf-normal-sdt` profile; graphical hosts get the interpretations of the
  # `konf-normal-sdt-desktop` profile on top. Deviations are explicit
  # `grundschutz.requirements.<id>.exempt` reasons, which warn on every build.
  #
  # Requirement settings that belong to a single service live next to it:
  # KONF.2.4 `keepServices` where bluetooth/printing/avahi are enabled, and
  # the KONF.5.1 exemptions of the passwordless kiosk identities.
  nixosModules.dos =
    { config, lib, ... }:
    let
      # ZFS native encryption declared through disko, on the pool's root
      # dataset or on any dataset of it.
      encryptedPools = lib.attrNames (
        lib.filterAttrs (
          _: pool:
          (pool.rootFsOptions.encryption or "off") != "off"
          || lib.any (ds: (ds.options.encryption or "off") != "off") (lib.attrValues (pool.datasets or { }))
        ) (config.disko.devices.zpool or { })
      );

      # KONF.8.1's "notify" method reads the nixpkgs revision date from
      # system.nixos.versionSuffix (".YYYYMMDD.<rev>"), which channel
      # tarballs such as our npins pin lack ("pre<count>.<rev>", all mtimes
      # 1980). Take the date from the GitHub tarball of the same revision
      # (locked by rev, so it is fetched once per nixpkgs bump).
      nixpkgsRevision = config.system.nixos.revision;
      nixpkgsDate =
        builtins.substring 0 8
          (builtins.fetchTree {
            type = "github";
            owner = "NixOS";
            repo = "nixpkgs";
            rev = nixpkgsRevision;
          }).lastModifiedDate;
    in
    {
      imports = [ "${sources.dos}/profiles/konf-normal-sdt.nix" ];

      config = lib.mkMerge [
        {
          grundschutz.requirements = {
            # Keep the KEX/cipher/MAC rules of BSI TR-02102-4, but accept
            # Ed25519 host and user keys: every key here is Ed25519.
            "KONF.2.2".restrictKeyTypes = false;

            # The running system is traceable to a commit
            # (`nixos-version --configuration-revision`). jj keeps the working
            # copy as a commit, so a deploy from the default checkout is
            # almost always "dirty" in git's eyes.
            "KONF.2.5".allowDirty = true;

            "KONF.3.1".exempt = lib.mkIf (
              !config.systemd.tpm2.enable
            ) "no TPM in this machine (systemd.tpm2.enable = false)";

            "KONF.3.2" =
              if encryptedPools != [ ] then
                {
                  otherEncryption = "ZFS native encryption (passphrase) on zpool ${lib.concatStringsSep ", " encryptedPools}, declared via disko";
                }
              else
                { exempt = "storage is not encrypted (no encrypted zpool in disko)"; };

            # NixOS's default pool, explicitly authorized.
            "KONF.4.5".allowedTimeServers = [
              "0.nixos.pool.ntp.org"
              "1.nixos.pool.ntp.org"
              "2.nixos.pool.ntp.org"
              "3.nixos.pool.ntp.org"
            ];

            "KONF.4.4".exempt = "colmena deploys as root@<host> with key-only SSH (hive.nix)";

            # Notify (journal, desktop notification) once nixpkgs is older
            # than 14 days, on servers too; they don't upgrade themselves.
            "KONF.8.1".method = "notify";
            "KONF.8.2".exempt = "updates are pushed centrally with colmena from the npins-pinned config";
          };

          system.configurationRevision = lib.mkIf (_configurationRevision != null) _configurationRevision;

          system.nixos.versionSuffix = lib.mkIf (
            nixpkgsRevision != null && builtins.match "\\.[0-9]{8}\\..*" (lib.trivial.versionSuffix) == null
          ) ".${nixpkgsDate}.${builtins.substring 0 12 nixpkgsRevision}";
        }

        (lib.mkIf config.tags.graphical {
          # Same as profiles/konf-normal-sdt-desktop.nix, which can't be
          # imported conditionally. (KONF.8.1 is "notify" everywhere.)
          grundschutz.requirements = {
            "KONF.3.8".automount = lib.mkDefault "noexec";
            "BER.3.12".exempt = "niri: screen lock is manual (swaylock), no idle lock configured";
          };
        })
      ];
    };
}
