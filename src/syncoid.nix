{ config, ... }:
let
  # tower's host key, from the single source of truth (src/host-keys.nix).
  towerHostPubkey = config.hostPubkeys.tower;
in
{
  nixosModules.syncoid =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      target = "root@tower:zdata/replicas/${config.networking.hostName}/zroot/safe";
      # The private key is root's user secret (src/user-secrets.nix); its
      # public half is committed next to it for eval-time use.
      sshKey = {
        privateKeyFile = config.age.secrets.user-root-syncoid_ed25519.path;
        publicKey = lib.fileContents ../secrets/per-user/root/syncoid_ed25519.pub;
      };
    in
    lib.mkMerge [
      {
        services.syncoid = {
          enable = true;
          sshKey = sshKey.privateKeyFile;
          user = "root"; # TODO
          group = "root"; # TODO
          commands = {
            "zroot/safe" = {
              inherit target;
              recursive = true;
              sendOptions = "w";
              recvOptions = "u";
              extraArgs = [ "--no-sync-snap" ];
            };
          };
        };
      }
      (lib.mkIf config.services.syncoid.enable {
        systemd.services."syncoid-zroot-safe" = {
          serviceConfig.BindReadOnlyPaths = [ sshKey.privateKeyFile ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
        };
        programs.ssh.knownHosts."tower".publicKey = towerHostPubkey;
        users.users.root.openssh.authorizedKeys.keys = [ sshKey.publicKey ]; # TODO
        environment.systemPackages = with pkgs; [
          lzop
          mbuffer
        ];
      })
    ];
}
