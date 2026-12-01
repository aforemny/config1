{ sources, ... }:
{
  nixosModules.claude-code =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    lib.mkIf config.tags.graphical (
      lib.mkMerge [
        {
          environment.systemPackages = with pkgs; [
            (builtins.getFlake "${
              builtins.unsafeDiscardStringContext sources."llm-agents.nix"
            }?narHash=${sources."llm-agents.nix".hash}").packages.${pkgs.stdenv.hostPlatform.system}.claude-code
          ];
        }
      ]
    );
  homeManagerModules.claude-code =
    { lib, osConfig, ... }:
    lib.mkIf (osConfig.tags.graphical or false) {
      state = {
        directories = [ ".claude" ];
        files = [ ".claude.json" ];
      };
    };
  _systems.defaultModules = [
    (builtins.getFlake "${builtins.unsafeDiscardStringContext sources.sbox}?narHash=${sources.sbox.hash}")
    .nixosModules.sbox
  ];
}
