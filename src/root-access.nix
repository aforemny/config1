{ config, ... }:
let
  inherit (config) users userPubkeys;
in
{
  # Root stays reachable on every host and in every boot variant with
  # aforemny's password and SSH key, independently of whether the aforemny
  # *identity* (his login user + home) is enabled -- otherwise opting the
  # aforemny identity out of a host (a router, or a guest/terminal boot) would
  # lock it out of administration. Administration is always `sudo su -` locally
  # or `ssh root@<host>`.
  #
  # The shared hashed-password secret is declared here (not in the aforemny
  # identity) because root and the anonymous container both read it even where
  # the aforemny user is absent.
  nixosModules.root-access =
    { config, ... }:
    {
      age.secrets.aforemny-hashed-password.rekeyFile = ../secrets/users/aforemny/hashed-password.age;
      users.users.root = {
        hashedPasswordFile = config.age.secrets.aforemny-hashed-password.path;
        openssh.authorizedKeys.keys = [ userPubkeys.aforemny ];
      };
      home-manager.users.root.imports = users.root.modules;
    };
}
