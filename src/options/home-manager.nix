{ lib, ... }:
{
  # homeManagerModules apply to every home-manager user (as nixosModules do to
  # every host); users.<name>.modules to that user only, e.g. their identity,
  # keys and accounts. A host enables home-manager for a user with
  # `home-manager.users.<name> = { };`.
  options.homeManagerModules = lib.mkOption {
    type = lib.types.attrsOf lib.types.deferredModule;
    default = [ ];
  };
  options.users = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options.modules = lib.mkOption {
          type = lib.types.listOf lib.types.deferredModule;
          default = [ ];
        };
      }
    );
    default = { };
  };
}
