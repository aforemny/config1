{ sources, ... }:
let
  strom = builtins.getFlake "${builtins.unsafeDiscardStringContext sources.strom}?narHash=${sources.strom.hash}";
  # Games are built with `nix run`/`nix build` from this flake. The pinned
  # source the launcher and GUI were built from, so their catalog and the
  # games always match and nothing fetches strom at runtime.
  flake = "path:${sources.strom}";
in
{
  # strom (kraftwerk-gaming/strom), Nix-packaged games: the gamepad launcher
  # (`strom-launcher`), the web catalog (`strom-gui`) and its strom:// handler.
  nixosModules.strom =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (strom.legacyPackages.${pkgs.stdenv.hostPlatform.system}) scripts;
    in
    lib.mkMerge [
      # strom-launcher on top of niri on the strom OS (src/identities/strom.nix).
      (lib.mkIf config.identities.strom.enable {
        programs.niri.config.settings.spawn-at-startup = [
          [ "strom-launcher" ]
        ];
      })
      (lib.mkIf config.tags.workstation (
        lib.mkMerge [
          {
            environment.systemPackages = [
              scripts.launcher
              scripts.gui
              scripts.strom-launch
              (pkgs.makeDesktopItem {
                name = "strom-launcher";
                desktopName = "strom";
                comment = "Gamepad launcher for strom's games";
                exec = "strom-launcher";
                categories = [ "Game" ];
              })
            ];
            environment.sessionVariables.STROM_FLAKE = flake;
            xdg.mime.defaultApplications."x-scheme-handler/strom" = "strom-launch.desktop";
            # uaccess for Steam/Valve and other controllers' hidraw devices.
            hardware.steam-hardware.enable = true;
          }
          # Proton.
          (lib.mkIf pkgs.stdenv.hostPlatform.isx86_64 {
            hardware.graphics.enable32Bit = true;
          })
        ]
      ))
    ];
  # Saves and wine prefixes, and the launcher's per-game picks.
  homeManagerModules.strom =
    { osConfig, lib, ... }:
    lib.mkIf (osConfig.tags.workstation or false) {
      state.directories = [
        ".strom"
        ".config/strom"
      ];
    };
}
