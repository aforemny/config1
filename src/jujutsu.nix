{ config, sources, ... }:
{
  nixosModules.jujutsu =
    { lib, pkgs, ... }:
    let
      inherit (import sources.wrappers { inherit pkgs; }) wrapperModules;
      settings = { };
    in
    {
      environment.systemPackages = [
        (wrapperModules.jujutsu.apply (
          {
            inherit pkgs settings;
            # The wrapper's JJ_CONFIG replaces the user's config; read that
            # after ours, so each user's identity (users.<name>.modules)
            # applies.
            env.JJ_CONFIG = lib.mkForce "${
              (pkgs.formats.toml { }).generate "jujutsu.toml" settings
            }:\${XDG_CONFIG_HOME:-\${HOME-}/.config}/jj/config.toml";
          }
          # The aarch64 hosts build jujutsu themselves (cache.nixos.org lacks
          # it), m1s under qemu-user on x1e, where spawning a missing command
          # gives exit 127 rather than ENOENT and fails a bisect snapshot test.
          // lib.optionalAttrs pkgs.stdenv.hostPlatform.isAarch64 {
            package = lib.mkForce (pkgs.jujutsu.overrideAttrs { doCheck = false; });
          }
        )).wrapper
      ];
    };
  # Per-repo config (`jj config edit --repo`) and its metadata live outside
  # the repo, keyed by repo id.
  homeManagerModules.jujutsu = {
    state.directories = [ ".config/jj/repos" ];
  };
  users.aforemny.modules = [
    (
      { pkgs, ... }:
      {
        xdg.configFile."jj/config.toml".source = (pkgs.formats.toml { }).generate "jujutsu.toml" {
          user = {
            name = "Alexander Foremny";
            email = "aforemny@posteo.de";
          };
        };
      }
    )
  ];
}
