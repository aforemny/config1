{
  systems.x1e.modules = [
    {
      # aforemny's personal laptop: his identity is the only boot (no guest
      # OS). The anonymous container rides the aforemny identity by default.
      identities.aforemny.enable = true;
      tags.workstation = true;
      networking.hostId = "05cfef68";
      i18n.supportedLocales = [
        "en_US.UTF-8/UTF-8"
        "de_DE.UTF-8/UTF-8"
      ];
    }
    {
      hardware.bluetooth.enable = true;
      # Pairings and link keys.
      state.directories = [ "/var/lib/bluetooth" ];
    }
    {
      # Enrolled fingerprints (fprintd is enabled by nixos-facter).
      state.directories = [ "/var/lib/fprint" ];
    }
    {
      services.usbmuxd.enable = true;
    }
    {
      services.fwupd.enable = true;
      # Downloaded metadata and pending.db, which records an update staged
      # for the next boot so its result can be reported afterwards.
      state.directories = [ "/var/lib/fwupd" ];
    }
    {
      # Last Wi-Fi/Bluetooth soft-block state, restored by systemd-rfkill.
      state.directories = [ "/var/lib/systemd/rfkill" ];
    }
    {
      # Each job may use every core already (cores = 0), so 16 parallel jobs
      # oversubscribe the 16 threads several times over and starve test
      # suites into timeouts.
      nix.settings.max-jobs = 4;
      # Build in RAM: unpacking and scanning trees of many small files (e.g.
      # Home Assistant's ~170k) is I/O-bound on ZFS. tmpfs defaults to half of
      # RAM and can spill into the 64G of swap; a build that outgrows it fails
      # with ENOSPC.
      fileSystems."/nix/var/nix/builds" = {
        fsType = "tmpfs";
        options = [ "mode=0755" ];
      };
    }
    (
      { pkgs, ... }:
      {
        services.printing = {
          enable = true;
          drivers = [
            pkgs.hplip
            pkgs.samsung-unified-linux-driver
            pkgs.splix
          ];
        };
        users.users.aforemny.extraGroups = [ "lp" ];
        unfree.packages = [ "samsung-unified-linux-driver" ];
      }
    )
    {
      # Steam, plus 32-bit graphics libraries it needs.
      programs.steam.enable = true;
      hardware.graphics.enable = true;
      hardware.graphics.enable32Bit = true;
      unfree.packages = [
        "steam"
        "steam-unwrapped"
        "steam-original"
        "steam-run"
      ];
    }
    (
      { pkgs, ... }:
      {
        # Android debugging.
        environment.systemPackages = [ pkgs.android-tools ];
        users.users.aforemny.extraGroups = [ "adbusers" ];
      }
    )
    (
      { pkgs, ... }:
      {
        powerManagement.enable = true;
        # No thermald: it refuses to run on DYTC ThinkPads ("Thermald can't
        # run on this platform"), where the EC/firmware owns thermals. Allow
        # writing /proc/acpi/ibm/fan instead, so a fan the EC leaves stuck
        # high can be re-armed with `echo level auto > /proc/acpi/ibm/fan`.
        boot.extraModprobeConfig = "options thinkpad_acpi fan_control=1";
        # The power key suspends; closing the lid does nothing, on battery,
        # on external power and docked alike.
        services.logind.settings.Login = {
          HandlePowerKey = "suspend";
          HandleLidSwitch = "ignore";
          HandleLidSwitchExternalPower = "ignore";
          HandleLidSwitchDocked = "ignore";
        };
        environment.systemPackages = with pkgs; [
          btop
          cpufrequtils
          pamixer
          powertop
          upower
        ];
        services.upower.enable = true;
        # Battery care (75-80%) is UPower's: its hwdb gives every battery
        # CHARGE_LIMIT=75,80, and a UPower client (the desktop shell, or
        # `upower`) toggles it, e.g. off to charge to 100% before travelling.
        # UPower keeps the toggle in charging-threshold-status ("1"/"0") and
        # re-applies it at start; seed it on (`f` never overwrites) and
        # persist it so the choice survives the rootfs rollback. Don't write
        # the sysfs thresholds directly (udev rule, TLP): a UPower client then
        # sees them as externally managed and locks the toggle.
        systemd.tmpfiles.settings.upower."/var/lib/upower/charging-threshold-status".f = {
          mode = "0640";
          argument = "1";
        };
        state.directories = [ "/var/lib/upower" ];
      }
    )
    {
      services.kmonad = {
        enable = true;
        keyboards = {
          "x1e-internal" = {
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
          "lenovo-trackpoint-ii" = {
            defcfg = {
              enable = true;
              fallthrough = true;
            };
            device = "/dev/input/by-id/usb-Lenovo_TrackPoint_Keyboard_II-event-kbd";
            config = ''
              (deflayer default caps esc lalt lmet)
              (defsrc esc caps lmet lalt)
            '';
          };
        };
      };
    }
    (
      {
        config,
        lib,
        ...
      }:
      {
        # Outgoing mail via msmtp. The SMTP password is aforemny's sealed user
        # secret (src/user-secrets.nix), so only aforemny and root can send. No setuid
        # wrapper to widen that: NixOS refuses setuid scripts, and msmtp
        # running as root would take -C and other options from any caller.
        programs.msmtp = {
          enable = true;
          setSendmail = true;
          accounts.default = {
            auth = true;
            tls = true;
            host = "mx.foremny.me";
            port = "587";
            user = "a@foremny.me";
            from = "a@foremny.me";
            passwordeval = "${config.systemd.package}/bin/systemd-creds decrypt --uid=aforemny /run/user-secrets/aforemny/a@foremny.me.cred -";
          };
        };
      }
    )
    {
      # On-access antivirus for the user's Downloads. clamav uses
      # StateDirectory=clamav (systemd chowns the bind mount), so the bare
      # /var/lib/clamav string persists the signature database correctly.
      services.clamav = {
        daemon.enable = true;
        clamonacc.enable = true;
        daemon.settings = {
          OnAccessPrevention = true;
          OnAccessIncludePath = "/home/aforemny/Downloads";
        };
        updater.enable = true;
      };
      systemd.tmpfiles.rules = [ "d /home/aforemny/Downloads 0755 aforemny aforemny -" ];
      state.directories = [ "/var/lib/clamav" ];
    }
    (
      { lib, ... }:
      {
        services.paperless = {
          enable = true;
          consumptionDirIsPublic = true;
          settings.PAPERLESS_OCR_LANGUAGE = "deu+eng";
          settings.PAPERLESS_OCR_ROTATE_PAGES = true;
          # Reachable from the home tailnet (e.g. winmax2) as
          # http://x1e.ts.nomath.org, through nginx; paperless itself stays on
          # 127.0.0.1:28981. Plain HTTP: the tailnet is WireGuard-encrypted, and
          # MagicDNS names get no public certificate.
          configureNginx = true;
          domain = "x1e.ts.nomath.org";
          settings.PAPERLESS_URL = lib.mkForce "http://x1e.ts.nomath.org";
        };
        services.nginx.virtualHosts."x1e.ts.nomath.org" = {
          forceSSL = false;
          # Document uploads (scans, invoices) exceed nginx's 1M default.
          extraConfig = "client_max_body_size 100M;";
        };
        # Only the tailnet reaches nginx; the LAN and Wi-Fi stay closed.
        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 80 ];
        # dataDir is created by the module via tmpfiles under user 'paperless'
        # (not StateDirectory=), so persist it with explicit ownership. Its redis
        # server uses StateDirectory= so a bare string is fine there.
        environment.persistence."/persist".directories = [
          {
            directory = "/var/lib/paperless";
            user = "paperless";
            group = "paperless";
            mode = "0700";
          }
        ];
        state.directories = [ "/var/lib/redis-paperless" ];
      }
    )
    (
      { pkgs, ... }:
      {
        # Brother portable scanner (brscan5 + DSSeries + airscan).
        hardware.sane = {
          enable = true;
          brscan5.enable = true;
          dsseries.enable = true;
          extraBackends = [ pkgs.sane-airscan ];
        };
        unfree.packages = [
          "brscan5"
          "brscan5-etc-files"
          "libsane-dsseries"
        ];
        services.udev.extraRules = ''
          #
          #   udev rules sample for Brother MFP
          #         version 1.0.2-0
          #
          #   Copyright (C) 2012-2016 Brother. Industries, Ltd.
          #
          #   copy to /etc/udev/rules.d or /lib/udev/rules.d
          #

          ACTION!="add", GOTO="brother_mfp_end"

          SUBSYSTEM=="usb", GOTO="brother_mfp_udev_1"
          SUBSYSTEM!="usb_device", GOTO="brother_mfp_end"
          LABEL="brother_mfp_udev_1"


          ATTR{idVendor}=="04f9", GOTO="brother_mfp_udev_2"
          ATTRS{idVendor}=="04f9", GOTO="brother_mfp_udev_2"
          GOTO="brother_mfp_end"
          LABEL="brother_mfp_udev_2"

          ATTRS{bInterfaceClass}!="0ff", GOTO="brother_mfp_end"
          ATTRS{bInterfaceSubClass}!="0ff", GOTO="brother_mfp_end"
          ATTRS{bInterfaceProtocol}!="0ff", GOTO="brother_mfp_end"

          MODE="0666"
          GROUP="scanner"
          ENV{libsane_matched}="yes"
          SYMLINK+="scanner-%k"

          LABEL="brother_mfp_end"
        '';
      }
    )
    (
      { pkgs, ... }:
      {
        # Arion works with Docker, but for NixOS-based containers Podman is used.
        virtualisation.docker.enable = false;
        virtualisation.podman = {
          enable = true;
          dockerSocket.enable = true;
          defaultNetwork.settings.dns_enabled = true;
        };
        users.users.aforemny.extraGroups = [ "podman" ];
        environment.systemPackages = [
          pkgs.arion
          # docker CLI to talk to podman
          pkgs.docker-client
        ];
        state.directories = [ "/var/lib/containers" ];
      }
    )
    (
      { pkgs, ... }:
      {
        # 3D-printing slicers.
        environment.systemPackages = with pkgs; [
          snapmaker-luban
          orca-slicer
        ];
        # nixpkgs.config does not merge lists across modules, so this replaces
        # the radicle-node entry from src/radicle.nix and has to repeat it.
        nixpkgs.config.permittedInsecurePackages = [
          "radicle-node-1.10.3"
          "snapmaker-luban-4.15.0"
        ];
        unfree.packages = [ "snapmaker-luban" ];
        home-manager.users.aforemny.imports = [
          {
            state.directories = [
              ".config/snapmaker-luban"
              ".config/OrcaSlicer"
              ".local/share/orca-slicer"
            ];
          }
        ];
      }
    )
    {
      home-manager.users.aforemny.imports = [
        (
          { pkgs, ... }:
          {
            home.packages = [ pkgs.hledger ];
            home.sessionVariables.LEDGER_FILE = "$HOME/src/finance/2021.journal";
            programs.bash.shellAliases.ledger = "hledger";
          }
        )
      ];
    }
  ];
}
