{
  nixosModules.snapmaker =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    lib.mkIf (config.tags.workstation or false && config.nixpkgs.hostPlatform.isx86_64) {
      environment.systemPackages = with pkgs; [
        orca-slicer
        snapmaker-luban
      ];
      insecure.packages = [ "snapmaker-luban" ];
      unfree.packages = [ "snapmaker-luban" ];
      home-manager.sharedModules = [
        {
          state.directories = [
            ".config/snapmaker-luban"
            ".config/OrcaSlicer"
            ".local/share/orca-slicer"
          ];
        }
      ];
    };
}
