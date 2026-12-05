{ config, ... }:
let
  inherit (config) users userPubkeys;
in
{
  nixosModules."users/aforemny" =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    lib.mkMerge [
      {
        # agenix decrypts before the `users` activation step, so this is in
        # place when the password is set (also root's, below).
        age.secrets.aforemny-hashed-password.rekeyFile = ../../secrets/users/aforemny/hashed-password.age;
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
      }
      {
        users = {
          users.root = {
            inherit (config.users.users.aforemny) hashedPasswordFile;
            openssh.authorizedKeys.keys = [ userPubkeys.aforemny ];
          };
        };
        home-manager.users.root.imports = users.root.modules;
      }
    ];
}
