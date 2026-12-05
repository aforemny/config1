{ lib, ... }:
{
  # Operator SSH public keys, one source of truth for the authorized_keys
  # entries sprinkled across modules (users/aforemny.nix, iso-image.nix, ...).
  #
  # NB: default.nix sets the agenix-rekey master identity to this same key
  # material directly -- it is the eval bootstrap and cannot read the module
  # tree, so that one copy stays there by necessity.
  options.userPubkeys = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    description = "Operator SSH public keys, keyed by user name.";
  };
  config.userPubkeys.aforemny = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBvRliydgYlyjKeMAEuVWWvmr82rZBXaA5ZM9U8r0pyN aforemny@x1e";
}
