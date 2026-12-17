{
  # The home-terminal OS: a niri desktop (m1's default boot) that autologs a
  # passwordless `terminal` user in and opens the Home Assistant dashboard as a
  # kiosk on login (see src/niri.nix's spawn-at-startup, gated on this
  # identity). A real desktop underneath; no personal identity.
  nixosModules.identity-terminal =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    lib.mkIf config.identities.terminal.enable {
      users.users.terminal = {
        uid = 1003;
        isNormalUser = true;
        group = "terminal";
        hashedPassword = "";
        extraGroups = [
          "audio"
          "networkmanager"
          "users"
          "video"
        ];
      };
      users.groups.terminal.gid = config.users.users.terminal.uid;
      users.allowNoPasswordLogin = true;
      grundschutz.requirements."KONF.5.1".exempt =
        "kiosk identity: passwordless `terminal` user, autologin";
      home-manager.users.terminal.imports = [ ];

      # The kiosk browser for the dashboard, opened fullscreen on login.
      environment.systemPackages = [ pkgs.chromium ];
      programs.niri.config.settings.spawn-at-startup = [
        [
          "chromium"
          "--kiosk"
          "--app=${config.identities.terminal.url}"
        ]
      ];

      # Autologin into niri; replace niri.nix's noctalia greeter.
      services.displayManager.noctalia-greeter.enable = lib.mkForce false;
      services.greetd = {
        enable = true;
        settings = {
          default_session = {
            command = "niri-session";
            user = "terminal";
          };
          initial_session = {
            command = "niri-session";
            user = "terminal";
          };
        };
      };
    };
}
