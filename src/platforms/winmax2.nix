{
  # GPD WIN Max 2 (2024, G1619-04): Ryzen 7 8840U with a Radeon 780M, 64 GB
  # LPDDR5 (16 GB of it reserved for the GPU in the firmware setup), a 1 TB
  # WD_BLACK SN770M, Intel AX210 WiFi/Bluetooth, built-in XInput gamepad. The
  # fingerprint reader (Chipsailing CS9711) has no libfprint driver. Hardware
  # from nixos-facter (winmax2.json, taken from the installer).
  platforms.winmax2 = {
    hardware.facter = {
      enable = true;
      reportPath = ./winmax2.json;
    };
    nixpkgs.hostPlatform = "x86_64-linux";
    system.stateVersion = "26.11";

    boot = {
      loader = {
        grub.enable = false;
        systemd-boot.enable = true;
        efi.canTouchEfiVariables = true;
      };
      # Early KMS, so the passphrase prompt comes up at native resolution.
      initrd.kernelModules = [ "amdgpu" ];
    };
    hardware.enableRedistributableFirmware = true;
    hardware.graphics.enable = true;
    fileSystems."/persist".neededForBoot = true;

    # Encrypted, so the host key on /persist (and with it every secret
    # rekeyed to winmax2) is safe at rest.
    disko.devices = {
      disk.main = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-WD_BLACK_SN770M_1TB_2338FP401931";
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
