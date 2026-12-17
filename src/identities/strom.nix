{
  # The strom OS: a gamepad/handheld boot (winmax2's default) that autologs a
  # passwordless `strom` user straight into niri, with strom-launcher on top
  # (the launcher and games come from src/strom.nix, gated on the same
  # identity). No personal identity -- only the generic home-manager modules.
  nixosModules.identity-strom =
    {
      config,
      lib,
      ...
    }:
    lib.mkIf config.identities.strom.enable {
      users.users.strom = {
        uid = 1002;
        isNormalUser = true;
        group = "strom";
        # Autologin, no password: the launcher is the whole session.
        hashedPassword = "";
        extraGroups = [
          "audio"
          "input"
          "networkmanager"
          "users"
          "video"
        ];
      };
      users.groups.strom.gid = config.users.users.strom.uid;
      users.allowNoPasswordLogin = true;
      grundschutz.requirements."KONF.5.1".exempt = "kiosk identity: passwordless `strom` user, autologin";
      # Generic home-manager only (no users.strom.modules identity).
      home-manager.users.strom.imports = [ ];

      # Autologin into niri; replace niri.nix's noctalia greeter.
      services.displayManager.noctalia-greeter.enable = lib.mkForce false;
      services.greetd = {
        enable = true;
        settings = {
          default_session = {
            command = "niri-session";
            user = "strom";
          };
          initial_session = {
            command = "niri-session";
            user = "strom";
          };
        };
      };
    };
}
