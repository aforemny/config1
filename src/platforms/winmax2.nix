{
  # GPD WIN Max 2: AMD Ryzen APU (Radeon iGPU), one M.2 2280 NVMe (plus a 2230
  # slot on later revisions), WiFi/Bluetooth, built-in XInput gamepad. Not
  # profiled yet: once booted into the installer (src/iso-image.nix), run
  #
  #   nixos-facter -o winmax2.json
  #
  # copy it to src/platforms/winmax2.json, replace the hand-written kernel
  # modules below with `hardware.facter`, and point disko at the NVMe's
  # /dev/disk/by-id name.
  platforms.winmax2 = {
    nixpkgs.hostPlatform = "x86_64-linux";
    system.stateVersion = "26.11";

    boot = {
      loader = {
        grub.enable = false;
        systemd-boot.enable = true;
        efi.canTouchEfiVariables = true;
      };
      initrd.availableKernelModules = [
        "nvme"
        "xhci_pci"
        "thunderbolt"
        "usb_storage"
        "usbhid"
        "sd_mod"
        "sdhci_pci"
      ];
      # Early KMS, so the console comes up at native resolution.
      initrd.kernelModules = [ "amdgpu" ];
      kernelModules = [ "kvm-amd" ];
    };
    hardware.cpu.amd.updateMicrocode = true;
    hardware.enableRedistributableFirmware = true;
    hardware.graphics.enable = true;
    fileSystems."/persist".neededForBoot = true;

    # Encrypted, so the host key on /persist (and with it every secret
    # rekeyed to winmax2) is safe at rest: someone types the passphrase at
    # boot, then guests get the launcher.
    disko.devices = {
      disk.main = {
        type = "disk";
        device = "/dev/nvme0n1";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "1G";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = [ "umask=0077" ];
              };
            };
            encryptedSwap = {
              size = "64G";
              content = {
                type = "swap";
                randomEncryption = true;
              };
            };
            zfs = {
              size = "100%";
              content = {
                type = "zfs";
                pool = "zroot";
              };
            };
          };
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
        options.ashift = "12";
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
  };
}
