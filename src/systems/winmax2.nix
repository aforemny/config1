{
  # GPD WIN Max 2: a handheld workstation, with strom for games (src/strom.nix).
  systems.winmax2.modules = [
    {
      # Default boot: aforemny's personal OS (with its anonymous container).
      # The strom gamepad OS is a boot specialisation on top; pick it from the
      # bootloader. workstation stays host-wide: both aforemny and the strom OS
      # want strom's launcher/games.
      identities.aforemny.enable = true;
      tags.workstation = true;
      networking.hostId = "88e9ba80";
    }
    (
      { lib, ... }:
      {
        specialisation.strom.configuration = {
          identities.aforemny.enable = lib.mkForce false;
          identities.strom.enable = true;
        };
      }
    )
    {
      # As on x1e: Esc/Caps Lock and Alt/Super swapped.
      services.kmonad = {
        enable = true;
        keyboards."winmax2-internal" = {
          defcfg = {
            enable = true;
            fallthrough = true;
          };
          device = "/dev/input/by-path/platform-i8042-serio-0-event-kbd";
          config = ''
            (deflayer default caps esc lalt lmet)
            (defsrc esc caps lmet lalt)
          '';
        };
      };
    }
    {
      # Pairings and link keys, e.g. of gamepads.
      hardware.bluetooth.enable = true;
      grundschutz.requirements."KONF.2.4".keepServices = [ "bluetooth" ];
      # Xbox controllers (BLE) discard a pairing that lacks the host's identity
      # key, which the kernel only distributes with privacy on; without it
      # they reconnect in a ~2s loop of failing GATT reads. Re-pair after.
      hardware.bluetooth.settings.General.Privacy = "device";
      # Re-pairing a controller paired elsewhere since needs no confirmation.
      hardware.bluetooth.settings.General.JustWorksRepairing = "always";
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
    {
      programs.niri.internalOutputScale = 1.8;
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
