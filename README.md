# NixOS homelab

Declarative NixOS configuration for every machine I run. It is **not a flake**:
`default.nix` evaluates every `src/**/*.nix` with `lib.evalModules`, and
dependencies are pinned with [npins](npins/) rather than a flake lock. A thin
`flake.nix` re-exposes the same tree (`nixosConfigurations`, `checks`,
`devShells`, `formatter`) for tools that expect a flake.

See [CLAUDE.md](CLAUDE.md) for the architecture, module conventions, and
operational notes (secrets, persistence, deployment).

## Hosts

| Host             | Role                                                          |
| ---------------- | ------------------------------------------------------------- |
| `apu`            | Router / gateway (PPPoE uplink, DHCP, DNS, firewall)          |
| `ap`             | L2 WiFi access point, bridged into `apu`'s LAN                |
| `tower`          | Headless ZFS NAS / server (public-facing, `nomath.org`)       |
| `apostolforemny` | Public server (`apostolforemny.de`), off the babel mesh       |
| `x1e`            | Workstation (ThinkPad X1 Extreme)                             |
| `winmax2`        | Handheld workstation (GPD WIN Max 2)                          |
| `pinebookpro`    | Laptop (Pine64 Pinebook Pro, aarch64)                         |
| `m1`             | Workstation (Apple Silicon M1, aarch64)                       |
| `m1s`            | Headless board (ODROID-M1S, aarch64)                          |

## Working on it

Enter the dev shell (`agenix`, `colmena`, `npins`) — `direnv` does this
automatically via `.envrc` (`use nix`), or run `nix-shell`.

```bash
# Fast eval-only check of a host (no build):
nix-instantiate --eval --read-write-mode \
  -A config.systems.<host>.config.system.build.toplevel.drvPath

# Build a host:
nix-build -A config.systems.<host>.config.system.build.toplevel

# Deploy with colmena (see hive.nix):
colmena apply --on <host>
```

## Access

```
ssh root@<hostname>
```
