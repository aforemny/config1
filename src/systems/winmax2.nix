{ sources, ... }:
let
  strom = builtins.getFlake "${builtins.unsafeDiscardStringContext sources.strom}?narHash=${sources.strom.hash}";
in
{
  # GPD WIN Max 2 as a couch console: no desktop, it boots straight into
  # strom's gamepad launcher (kraftwerk-gaming/strom) as the passwordless
  # `guest`. Maintenance is over SSH, or as aforemny on tty2 (Ctrl-Alt-F2).
  systems.winmax2.modules = [
    {
      tags.graphical = false;
      networking.hostId = "88e9ba80";
    }
    (
      { config, lib, ... }:
      {
        users.users.guest = {
          isNormalUser = true;
          description = "Guest";
          # No password: the kiosk below is its only way in.
          extraGroups = [
            "audio"
            "video"
          ];
        };
        services.cage = {
          enable = true;
          user = "guest";
          program = "${
            strom.legacyPackages.${config.nixpkgs.hostPlatform.system}.scripts.launcher
          }/bin/strom-launcher";
          # Allow VT switching, for a maintenance login on another tty.
          extraArguments = [ "-s" ];
          environment = {
            STROM_LAUNCHER_FULLSCREEN = "1";
            # The launcher builds games with `nix build` from this flake. Use
            # the pinned source the launcher was built from, so its catalog
            # and the games always match and nothing fetches strom at runtime.
            STROM_FLAKE = "path:${sources.strom}";
          };
        };
        # Back to the launcher if it, or cage, ever exits.
        systemd.services.cage-tty1.serviceConfig = {
          Restart = "always";
          RestartSec = 1;
        };
        # Wiped with the rootfs on every boot, the guest's home is fresh each
        # time; except for saves, wine prefixes and the launcher's per-game
        # picks.
        environment.persistence."/persist".users.guest.directories = [
          ".strom"
          ".config/strom"
        ];
        # Proton.
        hardware.graphics.enable32Bit = true;
        # uaccess for Steam/Valve and other controllers' hidraw devices.
        hardware.steam-hardware.enable = true;
      }
    )
    {
      # Bluetooth gamepads. Pair over SSH with `bluetoothctl`.
      hardware.bluetooth.enable = true;
      state.directories = [ "/var/lib/bluetooth" ];
    }
    {
      # It is also a builder and a Minecraft server (src/nix-remote-builder.nix,
      # src/minecraft-server.nix): closing the lid must not take those down.
      # Only the power key suspends.
      services.logind.settings.Login = {
        HandlePowerKey = "suspend";
        HandleLidSwitch = "ignore";
        HandleLidSwitchExternalPower = "ignore";
        HandleLidSwitchDocked = "ignore";
      };
    }
    (
      { lib, ... }:
      {
        # A stable interface identifier on apu's network, independent of the
        # rotating prefix, so apu can let the Minecraft server through (see
        # wan-inbound-filter in src/dns.nix): lib.mkIPv6 _ "winmax2" "lan".
        networking.networkmanager.ensureProfiles.profiles.apu.ipv6 = {
          addr-gen-mode = lib.mkForce "eui64";
          token = "::f535:8286:d121:df76";
        };
      }
    )
  ];
}
