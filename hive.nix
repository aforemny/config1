let
  root = import ./. { };
  inherit (root) lib sources;
  inherit (root.config) systems;
in
lib.mapAttrs (name: system: {
  imports = system.modules;
  deployment = {
    targetHost = system.config.networking.fqdnOrHostName;
    targetUser = "root";
    allowLocalDeployment = true;
  };
}) systems
