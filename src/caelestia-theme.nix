{
  nixosModules.caelestia-theme =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    lib.mkIf (config.programs.niri.enable or false) {
      programs.dconf.enable = true;
      environment.systemPackages = with pkgs; [
        adw-gtk3
        papirus-icon-theme
        gsettings-desktop-schemas
      ];
      xdg.portal = {
        enable = true;
        extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
      };
    };

  homeManagerModules.caelestia-theme =
    {
      osConfig,
      lib,
      ...
    }:
    lib.mkIf (osConfig.programs.niri.enable or false) {
      xdg.configFile."caelestia/cli.json".text = builtins.toJSON {
        theme = {
          enableTerm = true;
          enableFuzzel = true;
          enableGtk = true;
          enableBtop = false;
          enableQt = false;
          enableChromium = false;
          enableHypr = false;
          enableDiscord = false;
          enableSpicetify = false;
          enablePandora = false;
          enableNvtop = false;
          enableHtop = false;
          enableWarp = false;
          enableZed = false;
          enableCava = false;
        };
      };

      programs.bash.initExtra = lib.mkAfter ''
        if [[ $- == *i* ]] && [ -r "$HOME/.local/state/caelestia/sequences.txt" ]; then
          cat "$HOME/.local/state/caelestia/sequences.txt"
        fi
      '';
    };
}
