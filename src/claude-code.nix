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
      # Only skills and rules are managed: they are symlinked into the
      # persisted ~/.claude, while settings.json stays writable (Claude Code
      # and `herdr integration install` edit it). The package comes from
      # llm-agents.nix above.
      programs.claude-code = {
        enable = true;
        package = null;
        # jj, and a jj workspace per non-trivial task; the rule (always
        # loaded) points agents in a jj repo at the skill.
        skills.jj = ./claude-code/skills/jj;
        rules.jj = ./claude-code/rules/jj.md;
      };
    };
  _systems.defaultModules = [
    (builtins.getFlake "${builtins.unsafeDiscardStringContext sources.sbox}?narHash=${sources.sbox.hash}")
    .nixosModules.sbox
  ];
}
