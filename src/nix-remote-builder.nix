{ config, lib, ... }:
let
  builder = "winmax2";
  clients = [
    "x1e"
    "m1"
    "pinebookpro"
    "m1s"
  ];
  # The clients' nix-daemons log in with this key. Rotate with
  # `agenix generate -f nix-remote-builder-key`.
  clientKey = lib.fileContents ../secrets/generated/nix-remote-builder-key.pub;
in
{
  # winmax2 (64 GB of RAM) builds for the other machines, aarch64 included
  # through its binfmt emulation (see emulated-systems.nix). A client that
  # can't reach it, e.g. when it is off, builds locally.
  systems =
    lib.genAttrs clients (_: {
      modules = [
        (
          { config, ... }:
          {
            age.secrets.nix-remote-builder-key.generator.script = "ssh-ed25519-pub";
            nix = {
              distributedBuilds = true;
              buildMachines = [
                {
                  hostName = builder;
                  sshUser = "nix-ssh";
                  sshKey = config.age.secrets.nix-remote-builder-key.path;
                  protocol = "ssh-ng";
                  systems = [
                    "x86_64-linux"
                    "aarch64-linux"
                  ];
                  maxJobs = 4;
                  speedFactor = 2;
                  supportedFeatures = [
                    "benchmark"
                    "big-parallel"
                    "kvm"
                    "nixos-test"
                  ];
                }
              ];
              # Let the builder fetch dependencies from the cache itself rather
              # than through the client.
              settings.builders-use-substitutes = true;
            };
          }
        )
        {
          programs.ssh.knownHosts.${builder}.publicKey =
            config.systems.${builder}.config.age.rekey.hostPubkey;
        }
      ];
    })
    // {
      ${builder}.modules = [
        {
          # 16 cores, 64 GB nominal (46 GB usable). The defaults (max-jobs 16,
          # cores 0 = all) let up to 16 builds each spawn 16 compiler jobs:
          # deploying x1e ran ten *craft cargo builds at once, load ~190, RAM
          # exhausted, none finishing in 45 min. 4 builds x 4 cores fills the
          # CPU without thrashing.
          nix.settings = {
            max-jobs = 4;
            cores = 4;
          };
          nix.sshServe = {
            enable = true;
            protocol = "ssh-ng";
            write = true;
            # Clients send unsigned paths of their own.
            trusted = true;
            keys = [ clientKey ];
          };
        }
      ];
    };
}
