{ config, ... }:
let
  inherit (config) users userPubkeys;
in
{
  # Alexander's personal login and home-manager identity. Opt-in: a host (or a
  # boot specialisation) enables it with `identities.aforemny.enable = true`,
  # so his user, keys and accounts land only where he actually logs in. Root
  # access is separate and always on (see src/root-access.nix); the shared
  # hashed-password secret is declared there too. The anonymous container rides
  # this identity (see src/users/anonymous.nix).
  nixosModules."users/aforemny" =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    lib.mkIf config.identities.aforemny.enable {
      users = {
        users.aforemny = {
          uid = 1000;
          isNormalUser = true;
          group = "aforemny";
          hashedPasswordFile = config.age.secrets.aforemny-hashed-password.path;
          openssh.authorizedKeys.keys = [ userPubkeys.aforemny ];
          extraGroups = [
            "audio"
            "networkmanager"
            "users"
            "video"
            "wheel"
          ];
        };
        groups.aforemny.gid = config.users.users.aforemny.uid;
      };
      home-manager.users.aforemny.imports = users.aforemny.modules;
    };
}
