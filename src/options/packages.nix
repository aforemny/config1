{ lib, ... }:
{
  # Standalone packages built from this tree (not tied to a host), exposed as
  # the flake's packages.<system> and reachable as `nix-build -A config.packages.<name>`.
  options.packages = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.package;
    default = { };
  };
}
