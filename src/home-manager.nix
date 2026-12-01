{ config, sources, ... }:
{
  nixosModules.homeManager =
    let
      inherit (config) homeManagerModules;
    in
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [ "${sources.home-manager}/nixos" ];
      config = {
        home-manager = {
          useGlobalPkgs = true;
          # Install packages with the system closure. Otherwise activation builds a
          # user environment on boot, within home-manager-<user>.service's timeout.
          useUserPackages = true;
          # Every user gets these; each enables home-manager for itself
          # (`home-manager.users.<name>.imports = users.<name>.modules;`).
          sharedModules = lib.attrValues homeManagerModules ++ [ { home.stateVersion = "25.11"; } ];
        };
      };
    };
}
