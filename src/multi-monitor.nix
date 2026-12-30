{
  nixosModules.multi-monitor =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    # Sunshine streams aforemny's session and seals his secret, so it is part
    # of his identity, not a generic graphical feature.
    lib.mkIf (config.identities.aforemny.enable && (config.tags.graphical or false)) {
      environment.systemPackages = with pkgs; [
        moonlight-qt
        wayvnc
      ];
      programs.niri.config.settings.outputs = lib.mkIf (config.networking.hostName != "x1e") {
        x1e = {
          create-virtual = null;
          # Off until a stream needs it: `niri msg output x1e on` (and `off`
          # again afterwards). A virtual output that is off still exists, so
          # it keeps its name and settings.
          off = null;
          mode = "3840x2160@60.002";
          scale = 2;
        };
      };
      services.sunshine = {
        enable = true;
        autoStart = true;
        capSysAdmin = true;
        # Web UI (admin, pairing) only from localhost: until credentials are
        # set, whoever reaches it first can claim the admin account.
        settings.origin_web_ui_allowed = "pc";
      };
      # Never leave the web UI in its unclaimed first-run state: (re)set the
      # admin credentials from agenix before every start. `--creds` only
      # rewrites the credentials in sunshine_state.json; pairings are kept.
      # The secret stays root-only; user-secrets seals it as a user-scoped
      # credential at ~/.secrets/sunshine-password.cred for the user service.
      age.secrets.sunshine-password.generator.script = "alnum-nonl";
      user-secrets.sealed.aforemny.sunshine-password = "sunshine-password";
      systemd.user.services.sunshine.serviceConfig = {
        # The ID must match the name sealed into the credential (its file name).
        LoadCredentialEncrypted = "sunshine-password.cred:/run/user-secrets/aforemny/sunshine-password.cred";
        ExecStartPre = pkgs.writeShellScript "sunshine-creds" ''
          exec ${config.services.sunshine.package}/bin/sunshine --creds aforemny \
            "$(cat "$CREDENTIALS_DIRECTORY/sunshine-password.cred")"
        '';
      };
      # `openFirewall` would also open the web UI (TCP 47990); open only the
      # streaming ports.
      networking.firewall = {
        allowedTCPPorts = [
          47984
          47989
          48010
        ];
        allowedUDPPorts = [
          47998
          47999
          48000
          48002
          48010
        ];
      };
      hardware.uinput.enable = true;
      users.users.aforemny.extraGroups = [
        "input"
        "uinput"
      ];
    };
  # Sunshine's TLS identity, paired clients and settings made in its web UI.
  homeManagerModules.multi-monitor =
    { osConfig, lib, ... }:
    lib.mkIf (osConfig.services.sunshine.enable or false) {
      state.directories = [ ".config/sunshine" ];
    };
}
