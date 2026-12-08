{
  # hc ls, maintain agent state
  homeManagerModules.herdr =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    lib.mkIf (osConfig.tags.workstation or false) {
      home.packages = [ pkgs.herdr-core ];

      systemd.user.services.herdr-core = {
        Unit = {
          Description = "herdr-core (hc) headless agent runtime";
          Documentation = [ "https://herdr.dev/core/" ];
        };
        Service = {
          ExecStart = "${pkgs.herdr-core}/bin/herdr-core serve";
          Restart = "on-failure";
        };
        Install.WantedBy = [ "default.target" ];
      };

      state.directories = [ ".local/state/herdr-core" ];

      programs.bash.initExtra = lib.mkAfter ''
        claude() {
          hc attach "$(hc run --bg -- claude "$@" | jq -r '.address')"
        }
      '';
    };
}
