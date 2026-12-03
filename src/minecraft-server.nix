{ sources, ... }:
{
  nixosModules.minecraft-server =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Hermitcraft Server Pack, pinned by ./minecraft-server/update-modpack.sh.
      modpackLock = lib.importJSON ./minecraft-server/modpack.json;
      modpack = pkgs.fetchModrinthModpack {
        pname = "hermitcraft-server";
        inherit (modpackLock) version url packHash;
      };
      # The players and operators of every server.
      players = {
        whitelist = {
          Alsbach = "9e479252-1c7d-45dc-a6ba-5fb8b659af86";
          elbueblo = "3d0afb8e-3289-4b18-90c6-e113eb636e5b";
        };
        files."ops.json".value = lib.mapAttrsToList (name: uuid: {
          inherit name uuid;
          level = 4;
        }) players.whitelist;
      };
      inherit (config.networking) hostName;
    in
    lib.mkMerge [
      (lib.mkIf (hostName == "tower" || hostName == "winmax2") {
        services.minecraft-servers = {
          enable = true;
          eula = true;
          openFirewall = true;
        };
        nixpkgs.overlays = [ (import "${sources.nix-minecraft}/overlay.nix") ];
        unfree.packages = [ "minecraft-server" ];
        state.directories = [ config.services.minecraft-servers.dataDir ];
      })
      (lib.mkIf (hostName == "tower") {
        services.minecraft-servers.servers.fabric = players // {
          enable = true;
          jvmOpts = "-Xms2G -Xmx4G";
          # Minecraft and Fabric loader versions follow the modpack.
          package =
            pkgs.fabricServers."fabric-${lib.replaceStrings [ "." ] [ "_" ] modpackLock.minecraft}".override
              {
                loaderVersion = modpackLock.fabricLoader;
                jre_headless = pkgs.jdk25_headless;
              };
          symlinks = {
            mods = "${modpack}/mods";
            datapacks = "${modpack}/datapacks";
          };
          serverProperties = {
            difficulty = 3;
            enforce-whitelist = true;
            level-type = "large_biomes";
            motd = "Hermitcraft Server Pack ${modpackLock.version}, large biomes";
            view-distance = 24;
            white-list = true;
          };
        };
        networking.firewall.allowedUDPPorts = [ 24454 ];
        # Published as mc1.nomath.org by src/dns.nix.
        dns.dynamicAAAA = [ "mc1" ];
      })
      # A second, plain vanilla server, on winmax2's 64 GB of RAM.
      (lib.mkIf (hostName == "winmax2") {
        services.minecraft-servers.servers.vanilla = players // {
          enable = true;
          jvmOpts = "-Xms4G -Xmx8G";
          package = pkgs.vanillaServers.vanilla;
          serverProperties = {
            difficulty = 3;
            enforce-whitelist = true;
            motd = "nomath.org vanilla";
            white-list = true;
          };
        };
        # Published as mc2.nomath.org by src/dns.nix.
        dns.dynamicAAAA = [ "mc2" ];
      })
    ];
  _systems.defaultModules = [ "${sources.nix-minecraft}/modules/minecraft-servers.nix" ];
}
