{ sources, ... }:
{
  platforms.m1 =
    { lib, pkgs, ... }:
    lib.mkMerge [
      {
        disko.devices = {
          disk.esp = {
            type = "disk";
            device = "/dev/disk/by-partuuid/eab932c7-700e-4dd2-bd74-65796f693a98";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          disk.linux = {
            type = "disk";
            device = "/dev/disk/by-partuuid/6e40af2b-9bec-4703-a5e2-c2c11f190275";
            content = {
              type = "zfs";
              pool = "zroot";
            };
          };
          # The disk is shared with macOS, so disko must not partition it:
          # this partition is carved out of the end of the former (larger)
          # zroot partition by hand, before disko runs, with
          #
          #   sgdisk -d 5 \
          #     -n 5:15268870:57871477 -t 5:8300 -u 5:6e40af2b-9bec-4703-a5e2-c2c11f190275 \
          #     -n 7:57871478:59968629 -t 7:8200 -u 7:b999a059-bb4d-4512-80a6-278f0b90d7e7 \
          #     /dev/nvme0n1
          disk.swap = {
            type = "disk";
            device = "/dev/disk/by-partuuid/b999a059-bb4d-4512-80a6-278f0b90d7e7";
            content = {
              type = "swap";
              randomEncryption = true;
            };
          };
          zpool.zroot = {
            type = "zpool";
            rootFsOptions = {
              acltype = "posixacl";
              atime = "off";
              compression = "zstd";
              mountpoint = "none";
              xattr = "sa";
              encryption = "aes-256-gcm";
              keyformat = "passphrase";
              keylocation = "prompt";
            };
            options = {
              ashift = "12";
            };
            datasets = {
              "local" = {
                type = "zfs_fs";
                options.mountpoint = "none";
                options."com.sun:auto-snapshot" = "false";
              };
              "local/nix" = {
                type = "zfs_fs";
                mountpoint = "/nix";
              };
              "local/cache" = {
                type = "zfs_fs";
                mountpoint = "/var/cache";
              };
              "local/root" = {
                type = "zfs_fs";
                mountpoint = "/";
                postCreateHook = "zfs list -t snapshot -H -o name | grep -E '^zroot/local/root@blank$' || zfs snapshot zroot/local/root@blank";
              };
              "safe" = {
                type = "zfs_fs";
                options.mountpoint = "none";
                options."com.sun:auto-snapshot" = "true";
              };
              "safe/persist" = {
                type = "zfs_fs";
                mountpoint = "/persist";
              };
            };
          };
        };
      }
      {
        hardware = {
          asahi.enable = true;
          facter = {
            enable = true;
            reportPath = ./m1.json;
          };
        };
      }
      {
        boot.loader = {
          efi.canTouchEfiVariables = false;
          systemd-boot.enable = true;
        };
        hardware = {
          asahi = {
            extractPeripheralFirmware = true;
            peripheralFirmwareDirectory = ./m1;
          };
          asahi.setupAsahiSound = true;
          graphics.enable = true;
        };
        # Aurora Silicon's kernel (an Asahi fork) instead of nixos-apple-silicon's:
        # only `linux-asahi` and the bindgen it builds with come from Aurora's
        # overlay, so the rest of the stack (m1n1, U-Boot, Mesa, audio) stays as
        # nixos-apple-silicon pins it. m1n1 and U-Boot still take their device
        # trees from this kernel. Its overlay comes after nixos-apple-silicon's
        # (which is `mkBefore`), so this `linux-asahi` wins.
        #
        # The pin is frozen at a8e57a9, Aurora's last 7.2 kernel (7.2.10): from
        # a816d0e on it is 7.3, which ZFS 2.4.4 does not build against, and
        # m1's root pool is ZFS. Unfreeze it once nixpkgs' ZFS supports 7.3.
        nixpkgs.overlays = [
          (
            final: prev:
            let
              aurora = (import "${sources.nixos-aurora}/overlay.nix") final prev;
              # Aurora's kernel adds `HOSTLDFLAGS=-fuse-ld=bfd -Wl,-rpath,…` to
              # its make flags, which ZFS passes on to configure and make
              # unquoted, so the space splits it (`configure: error:
              # unrecognized option: -Wl,-rpath,…`). Host flags only matter for
              # the kernel's host tools, which its -dev output ships built.
              withoutHostLdFlags = lib.filter (
                flag: !(lib.hasPrefix "HOSTLDFLAGS=" flag || lib.hasPrefix "KERNEL_HOSTLDFLAGS=" flag)
              );
            in
            {
              inherit (aurora) aurora-bindgen;
              linux-asahi = lib.makeOverridable (
                args:
                (aurora.linux-asahi.override args).extend (
                  kfinal: kprev: {
                    # Aurora's kernel has CONFIG_EFI_STUB=y but, booted by
                    # GRUB there, does not declare it; systemd-boot refuses a
                    # kernel without the feature.
                    kernel = kprev.kernel.overrideAttrs (old: {
                      passthru = old.passthru // {
                        features = old.passthru.features // {
                          efiBootStub = true;
                        };
                      };
                    });
                    zfs_2_4 = kprev.zfs_2_4.overrideAttrs (old: {
                      configureFlags = withoutHostLdFlags old.configureFlags;
                      makeFlags = withoutHostLdFlags old.makeFlags;
                      # The kernel's scripts/gen-btf.sh runs `llvm-objcopy`
                      # from PATH on every module; without it, every configure
                      # probe module fails (`CONFIG_MODULES is defined... no`).
                      # The LLVM Aurora builds its kernel with.
                      nativeBuildInputs = old.nativeBuildInputs ++ [ final.llvmPackages_22.llvm ];
                    });
                  }
                )
              ) { };
            }
          )
        ];
        # Aurora's kernel omits nixpkgs' x86/PCI default initrd modules
        # (ata_piix, sata_*, pata_marvell, [eou]hci_*, xhci_pci_prom21,
        # hid_lenovo), and the initrd fails on a missing one. Keep every other
        # default instead: hid_apple drives the internal keyboard that types
        # the zroot passphrase.
        boot.initrd.includeDefaultModules = false;
        boot.initrd.availableKernelModules = [
          "ahci"
          "nvme"
          "sd_mod"
          "sr_mod"
          "mmc_block"
          "xhci_hcd"
          "xhci_pci"
          "usbhid"
          "hid_generic"
          "hid_apple"
          "hid_roccat"
          "hid_logitech_hidpp"
          "hid_logitech_dj"
          "hid_microsoft"
          "hid_cherry"
          "hid_corsair"
        ];
        boot.initrd.kernelModules = [ "dm_mod" ];
        # m1 has no TPM (and Aurora's kernel no tpm-tis/tpm-crb): with systemd's
        # TPM2 support on, anything pulling in tpm2.target waits 90 s for
        # /dev/tpm0 (see tower).
        systemd.tpm2.enable = false;
        boot.initrd.systemd.tpm2.enable = false;
        networking.networkmanager.wifi.backend = "iwd";
        services.libinput.enable = true;
        # Battery state for the desktop shell (Noctalia).
        services.upower.enable = true;
        system.stateVersion = "23.11";
        fileSystems."/persist".neededForBoot = true;
      }
      {
        services.kmonad = {
          enable = true;
          keyboards = {
            "m1-internal" = {
              defcfg = {
                enable = true;
                fallthrough = true;
              };
              device = "/dev/input/by-path/platform-23510c000.spi-cs-0-event-kbd";
              config = ''
                (deflayer default caps esc)
                (defsrc esc caps)
              '';
            };
          };
        };
        boot.extraModprobeConfig = ''
          options hid_apple fnmode=2
        '';
      }
    ];
}
