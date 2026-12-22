{
  nixosModules.steam =
    { config, lib, ... }:
    lib.mkIf (config.tags.workstation && config.nixpkgs.hostPlatform.isx86_64) {
      programs.steam.enable = true;
      hardware.graphics.enable = true;
      hardware.graphics.enable32Bit = true;
      unfree.packages = [
        "steam"
        "steam-unwrapped"
        "steam-original"
        "steam-run"
      ];
    };

  homeManagerModules.steam =
    { lib, osConfig, ... }:
    lib.mkIf osConfig.programs.steam.enable {
      state.directories = [
        ".local/share/Steam"
        ".steam"
      ];
    };
}
