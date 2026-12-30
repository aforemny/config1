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
        # The controller's firmware sends its two underside back buttons as
        # keys on its keyboard interface, in mouse and gamepad mode alike:
        # left SysRq (= Print, a niri screenshot), right Pause. Make them
        # unbound F13/F14 instead; its other (mouse-mode) keys pass through.
        keyboards."winmax2-controller" = {
          defcfg = {
            enable = true;
            fallthrough = true;
            compose.key = null;
          };
          device = "/dev/input/by-id/usb-_Mouse_for_Windows-if01-event-kbd";
          config = ''
            (defsrc ssrq pause)
            (deflayer default f13 f14)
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
      # The 16:10 4K USB-C portable monitor. Matched by make/model/serial so
      # it follows the monitor to any port. 30 Hz: at 60 Hz, the 3840x2400
      # mode needs ~14 Gbps, but the link only trains at HBR (4x2.7 Gbps)
      # instead of the HBR2 it reports, and the picture shows green streaks.
      programs.niri.config.settings.outputs."Horner Electric Inc Type-c demoset-1" = {
        mode = "3840x2400@29.997";
        scale = 1.875;
      };
      # Clicking the (button-less) clickpad with one, two or three fingers is
      # a left, right or middle click, wherever on the pad (libinput's default
      # on a clickpad is bottom-edge button areas, with no middle button).
      # Tapping with one, two or three fingers does the same.
      programs.niri.config.settings.input.touchpad = {
        click-method = "clickfinger";
        tap = null;
      };
    }
    (
      { pkgs, ... }:
      let
        wakeSources = [
          "/sys/devices/platform/PNP0C0C:00/power/wakeup"
          "/sys/devices/platform/i8042/serio0/power/wakeup"
          "/sys/devices/platform/AMDI0010:01/i2c-1/i2c-GXTP7385:00/power/wakeup"
        ];
        lidClosed = "${pkgs.gnugrep}/bin/grep -q closed /proc/acpi/button/lid/*/state";
      in
      {
        systemd.services.lid-guarded-wake = {
          description = "Wake from suspend only with the lid open";
          wantedBy = [ "sleep.target" ];
          before = [ "sleep.target" ];
          unitConfig.StopWhenUnneeded = true;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            if ${lidClosed}; then w=disabled; else w=enabled; fi
            for f in ${toString wakeSources}; do
              if [ -e "$f" ]; then echo "$w" > "$f"; fi
            done
          '';
          preStop = ''
            if ${lidClosed}; then
              ${pkgs.systemd}/bin/systemd-run --no-block --on-active=10s \
                ${pkgs.bash}/bin/sh -c '${lidClosed} && exec ${pkgs.systemd}/bin/systemctl suspend --check-inhibitors=no'
            fi
          '';
        };
      }
    )
    (
      { pkgs, ... }:
      let
        mic = "alsa_input.pci-0000_64_00.6.analog-stereo";
        speaker = "alsa_output.pci-0000_64_00.6.analog-stereo";
      in
      {
        # The internal mic (SN6140 pin 0x1a) is a single capsule on the right
        # channel; the left one is digital silence, so a mono downmix lost
        # 6 dB and a stereo recording was one-sided. Feed the right channel to
        # both (in the node's audioconvert, so the source keeps its name and
        # stays the default). The headset jack shares this node; a mono
        # headset mic is duplicated on both channels, so it passes unchanged.
        services.pipewire.wireplumber.extraConfig."60-winmax2-internal-mic" = {
          "monitor.alsa.rules" = [
            {
              matches = [ { "node.name" = mic; } ];
              actions.update-props."audioconvert.filter-graph.0" = builtins.toJSON {
                nodes = [
                  {
                    type = "builtin";
                    name = "mix";
                    label = "mixer";
                    control = {
                      "Gain 1" = 0.0;
                      "Gain 2" = 1.0;
                    };
                  }
                  {
                    type = "builtin";
                    name = "l";
                    label = "copy";
                  }
                  {
                    type = "builtin";
                    name = "r";
                    label = "copy";
                  }
                ];
                links = [
                  {
                    output = "mix:Out";
                    input = "l:In";
                  }
                  {
                    output = "mix:Out";
                    input = "r:In";
                  }
                ];
                inputs = [
                  "mix:In 1"
                  "mix:In 2"
                ];
                outputs = [
                  "l:Out"
                  "r:Out"
                ];
              };
            }
          ];
        };
        # A second input, "Mic (echo-cancelled)": the internal mic with the
        # internal speaker's output (its monitor, so every app is covered)
        # cancelled out by WebRTC AEC, then denoised by RNNoise, which also
        # takes out keyboard clicks (WebRTC's noise suppression only handles
        # steady noise). Pinned to those two devices, never falling back to
        # others; every stream is passive, so the mic only runs while
        # something records from it. Not made the default input. The AEC
        # output alone stays available as "Mic (echo-cancelled, no denoise)".
        services.pipewire.extraConfig.pipewire."60-winmax2-echo-cancel" = {
          "context.modules" = [
            {
              name = "libpipewire-module-echo-cancel";
              args = {
                "library.name" = "aec/libspa-aec-webrtc";
                "monitor.mode" = true;
                "capture.props" = {
                  "node.name" = "echo-cancel-capture";
                  "target.object" = mic;
                  "node.passive" = true;
                  "node.dont-fallback" = true;
                  "audio.position" = [ "MONO" ];
                };
                "sink.props" = {
                  "node.name" = "echo-cancel-monitor";
                  "target.object" = speaker;
                  "node.passive" = true;
                  "node.dont-fallback" = true;
                };
                "source.props" = {
                  "node.name" = "echo-cancel-aec-source";
                  "node.description" = "Mic (echo-cancelled, no denoise)";
                  "audio.position" = [ "MONO" ];
                  # Below the ALSA source's, so it never becomes the default.
                  "priority.session" = 90;
                };
              };
            }
            {
              name = "libpipewire-module-filter-chain";
              args = {
                "node.description" = "Mic (echo-cancelled)";
                "media.name" = "Mic (echo-cancelled)";
                "filter.graph".nodes = [
                  {
                    type = "ladspa";
                    name = "rnnoise";
                    plugin = "${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so";
                    label = "noise_suppressor_mono";
                    control = {
                      # Voice probability below which a frame is muted; the
                      # grace period keeps word endings.
                      "VAD Threshold (%)" = 50.0;
                      "VAD Grace Period (ms)" = 200;
                      "Retroactive VAD Grace (ms)" = 0;
                    };
                  }
                ];
                # RNNoise only works at 48 kHz.
                "audio.rate" = 48000;
                "audio.position" = [ "MONO" ];
                "capture.props" = {
                  "node.name" = "echo-cancel-rnnoise-capture";
                  "target.object" = "echo-cancel-aec-source";
                  "node.passive" = true;
                  "node.dont-fallback" = true;
                };
                "playback.props" = {
                  # The name the AEC source had, so streams WirePlumber
                  # remembers on it now get the denoised signal.
                  "node.name" = "echo-cancel-source";
                  "media.class" = "Audio/Source";
                  "priority.session" = 100;
                };
              };
            }
          ];
        };
      }
    )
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
