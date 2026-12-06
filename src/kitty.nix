{ config, ... }:
let
  inherit (config) wrapperModules;
in
{
  nixosModules.kitty =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.kitty;
      kitty = wrapperModules.kitty.extend { inherit pkgs; };
    in
    {
      options.programs.kitty = {
        package = lib.mkOption {
          type = lib.types.package;
          default =
            (kitty.config.apply {
              inherit (cfg.config) settings extraSettings;
            }).wrapper;
          readOnly = true;
        };
        config = {
          settings = lib.mkOption {
            type = kitty.options.settings.type;
            default = { };
          };
          extraSettings = lib.mkOption {
            type = kitty.options.extraSettings.type;
            default = "";
          };
        };
      };
      config = lib.mkMerge [
        {
          environment.systemPackages = [ config.programs.kitty.package ];
        }
        {
          programs.kitty.config = lib.mkMerge [
            {
              settings = {
                inherit (config.systemFont) font_family; # TODO font_size;
                # Close windows/tabs without asking, even with a running program.
                confirm_os_window_close = 0;
              };
            }
            {
              extraSettings = ''
                map shift+page_up scroll_page_up
                map shift+page_down scroll_page_down
              '';
            }
            {
              settings = {
                cursor_trail = 1;
                cursor_trail_start_threshold = 0;
              };
            }
          ];
        }
      ];
    };
}
