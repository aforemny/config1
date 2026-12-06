{
  # niri-wm/niri#3800 willybarret's virtual-outputs
  overlays.niri =
    final: prev:
    let
      src = final.fetchFromGitHub {
        owner = "willybarret";
        repo = "niri";
        rev = "7fd585dd44ed67644977dd9561bb6e8b3837f8f7";
        hash = "sha256-OWF03QF62Q8HJ3fCme3I3GX7dKX9YU+JD7bhTiIzfQ4=";
      };
    in
    {
      niri = prev.niri.overrideAttrs (old: {
        version = "26.04-unstable-pr3800";
        inherit src;
        cargoDeps = final.rustPlatform.fetchCargoVendor {
          inherit src;
          name = "niri-pr3800-vendor";
          hash = "sha256-Yqvambc4F7PdGkGxrxp5xD6PqAEAWmMgqOYZRY+TIBA=";
        };
        doInstallCheck = false;
      });
    };
}
