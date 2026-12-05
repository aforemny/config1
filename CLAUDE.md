# CLAUDE.md - Agent Instructions

## Context
This repository contains NixOS configurations for multiple systems (ap, apu, x1e, tower, m1) with shared modules and platform definitions.

## Project Structure
```
src/
├── systems/        # Per-host config (systems.<name>.modules)
├── platforms/      # Hardware platform definitions (disko, facter, boot)
├── features/       # Cross-cutting infra modules (state, persistence, rollback-rootfs)
├── conventions/    # Wiring conventions (e.g. tie platforms to systems)
├── options/        # Top-level module-system option declarations
├── users/          # User configurations
└── *.nix           # Individual service/program modules (all of src/ is auto-imported)
```

## Architecture
- Not a flake: `default.nix` evaluates every `src/**/*.nix` with `lib.evalModules`; dependencies are pinned with **npins** in `npins/`.
- `default.nix` auto-imports all of `src/` recursively (`*.nix` only — editor `*.nix~` backups are ignored), so a new module is active just by existing.
- Top-level options live in `src/options/` (`systems`, `platforms`, `nixosModules`, `overlays`, …). Reach a host's evaluated NixOS config at `config.systems.<name>.config`.
- **Runtime-state pairings** (declarative service config applied via OpenTofu *after* the unit starts) come from the `declarative-runtime` pin, imported as `${sources.declarative-runtime}/services/<svc>/module.nix`: Keycloak (`services.keycloak.runtime`) and Jellyfin (`services.jellyfin.runtime` — libraries/users/plugins). Each adds a `declarative-<svc>` reconciler unit whose tfstate lives under the service's (persisted) state dir. The pin tracks the `jellyfin` branch (carries the keycloak/jellyfin/forgejo/hetzner-dns pairings); re-point it in `npins/sources.json` (`npins update`) to pick up new services.

## Common Tasks

### System Configuration Updates
- Primary systems: `apu` (router/gateway), `ap` (L2 WiFi access point, bridged to `apu`), `x1e` (laptop), `tower` (headless ZFS NAS/server), `m1` (Apple Silicon Mac)
- Configuration pattern: platforms provide hardware, systems compose features
- After changes: `nix-build -A config.systems.<system>.config.system.build.toplevel` (or `colmena build --on <system>`)

### Code Standards
- Two layers: a top-level `src/*.nix` is a *top-level* module (`{ config, lib, pkgs, sources, ... }`) that usually defines `nixosModules.<name> = { config, lib, pkgs, ... }: …`; these apply to every host.
- Scope config to one host with `systems.<name>.modules = [ { /* nixos module */ } ];` (see `radicle.nix`, `dns.nix`).
- Home-manager has the same two layers: `homeManagerModules.<name>` apply to every home-manager user; anything identity-bearing (name/email, keys, accounts, remotes) goes into `users.<user>.modules` instead (see `git.nix`). A host enables home-manager for a user with `home-manager.users.<user>.imports = users.<user>.modules;` (see `users/aforemny.nix`).
- Maintain existing code style and indentation; format with `nixfmt` (RFC style, via `treefmt`) before committing.
- Verify changes before committing (see Quick Commands).

## Conventions

### Git Workflow
- Atomic commits with descriptive messages
- Feature branches for major changes
- Test on one system before deploying to all

### Module Organization
- Hardware-specific → `platforms/<name>.nix`
- System composition → `systems/<name>.nix`
- Reusable service/program modules → top-level `src/<name>.nix` (define `nixosModules.<name>`)
- Cross-cutting feature infra → `features/` (e.g. `state`, `persistence`, `rollback-rootfs`)
- User-specific → `users/<name>.nix`

### Security
- Secrets are `agenix-rekey` (age) only, under `secrets/` (asecret, the former GPG store, is gone). Imported, non-generated secrets keep their old store path: `age.secrets.<name>.rekeyFile = ../secrets/<path>.age`. Per-user secrets are every `secrets/per-user/<user>/**.age`, decrypted to `/run/user-secrets/<user>/<path>` (owned by the user) with `~/.secrets` linking there (`src/user-secrets.nix`); their agenix names are `user-<user>-<path>` with `/`, ` `, `@` mangled. Add one by encrypting to the master key: `rage -e -r "$(grep -o 'ssh-ed25519 [^"]*' default.nix)" -o secrets/<path>.age`, then `agenix rekey`.
- agenix-rekey: a secret with a `generator` defaults its `rekeyFile` to `secrets/generated/<name>.age`; per-host rekeyed copies are `secrets/rekeyed/<host>/<hash>-<name>.age`. Define reusable generators centrally in `src/agenix-rekey.nix` (`age.generators.<name>`) and reference them via `age.secrets.<name>.generator.script = "<name>"`. A generator may write an adjacent committed `<name>.pub` for eval-time public keys (see `ssh-ed25519-pub`, used by `radicle.nix`).
- Rotate/create secrets with `agenix generate [-f] <name>`, then `agenix rekey` (needs the master identity `~/.ssh/id_ed25519`; master pubkey in `default.nix`, host pubkeys in `src/host-keys.nix`).
- On rollback-rootfs hosts, agenix decrypts with the SSH host key **from `/persist`** — `age.identityPaths = [ "/persist/etc/ssh/ssh_host_ed25519_key" … ]` (set in `agenix-rekey.nix`, scoped to `fileSystems ? "/persist"`). The agenix *activation script* runs before impermanence bind-mounts `/etc/ssh` on cold boot, so the default `/etc/ssh` path gives "no readable identities" and **every** secret fails to decrypt; `/persist` is `neededForBoot` so it is mounted in time. Don't revert to the `/etc/ssh` default.
- No plaintext passwords in configs.
- Use systemd's `LoadCredential` for runtime secrets.

### Persistence
- Hosts with a rollback rootfs (e.g. `tower`) wipe `/` on boot (`features/rollback-rootfs.nix`); declare survivable paths via `state.directories` / `state.files`, which `features/persistence.nix` collects into `/persist`.
- Any stateful service MUST add its data dir (and `/var/lib/acme` if it terminates TLS), or it loses state every reboot.
- Verify persistence/secret/rollback changes with a **reboot, not `nixos-rebuild switch`** — `switch` hides cold-boot-only behaviour: the agenix host-key ordering (see *Security*), and secret-*content* changes for services that read the secret only at start (e.g. VPN-Confinement's `tvpn.service`, which `switch` does not restart).
- `state.directories` add/removes apply on a live `switch`: impermanence's bind mounts are plain `.mount` units the switch starts/stops, and `features/persistence.nix` adds an explicit `RequiresMountsFor=` for every `/persist` mount overlapping a service's `StateDirectory=`/`CacheDirectory=`/`LogsDirectory=`/`WorkingDirectory=`/`ReadWritePaths=`, so the unit text changes and the switch restarts the service after the mount. Whatever the service wrote to the ephemeral dir before is shadowed (lost, as on reboot). A service whose data dir isn't in those settings (tmpfiles-created: `radarr`, `nextcloud`, …) needs its own `unitConfig.RequiresMountsFor`, added **in the same change** that persists the dir — a constant entry doesn't change the unit text later.
- For a `DynamicUser=yes` service, persist `/var/lib/private/<name>`, **never** the public `/var/lib/<name>`: systemd keeps dynamic-user state under `/var/lib/private/`, and persisting the public path makes systemd migrate public→private on start (a `rename()` of a bind-mount) → `EBUSY` / `238/STATE_DIRECTORY`. State ends up owned by the name-derived dynamic UID (stable across boots; re-mints if it drifts). See `keycloak.nix`'s `declarative-keycloak-bootstrap`.
- A bare-string `state.directories` entry becomes a **root:root** `/persist` bind-mount. Services whose module creates the dataDir via `StateDirectory=` self-heal (systemd chowns the mount at start — e.g. `sonarr`); services that create it via plain **tmpfiles** (e.g. `radarr`, `jellyfin`) then can't write and crash (`Permission denied` / `Access to '…' is denied`). Persist those with impermanence's ownership form instead — `environment.persistence."/persist".directories = [ { directory = "/var/lib/jellyfin"; user = "jellyfin"; group = …; mode = "0700"; } ];` — not a bare `state.directories` string. impermanence sets ownership only when it **creates** the `/persist` source (`create-directories.bash`); it never re-chowns an existing one, so a dir already made wrong must be `chown`ed by hand (or its `/persist` source removed so it is recreated).
- That `EBUSY` cannot be cleared on the running host: the unit gets `RequiresMountsFor=/var/lib/<name>` and the impermanence mount is `RequiredBy=` it, so every start re-mounts the public path and re-triggers the migration — only *applying* the fixed config (a `switch` drops the obsolete mount) resolves it. Watch `/var/lib/private`'s mode too: it must be `0700`, and a `switch` (unlike a boot) can leave it `0755`, which makes a freshly-starting DynamicUser service refuse with `too permissive`. `lldap` hit both (was `/var/lib/lldap`, now `/var/lib/private/lldap`).

### Systemd sandboxing & shared-group file access
- Most hardened modules run `PrivateUsers=true` (transmission, jellyfin, sonarr, radarr, …), which maps **only the unit's own `User`+`Group`** into its namespace — every other uid/gid shows up as `nobody`. So for several services to share files (Transmission downloads → Sonarr/Radarr hardlink → Jellyfin reads, on `tower`'s `/srv/media`), the shared group must be each service's **primary `group`**, *not* a supplementary group (a supplementary group is unmapped → access denied). On `tower` that shared primary group is `transmission` (fixed `ids.gids`, stable across the rootfs rollback); see `servarr.nix` / `jellyfin.nix`. Hardlink imports also need the source file group-**writable** (`transmission` `settings.umask = "002"`), because `fs.protected_hardlinks` only lets you link a file you can write.
- Adding a service to the VPN namespace: `systemd.services.<svc>.vpnConfinement = { enable = true; vpnNamespace = "tvpn"; }`; expose its UI with a `vpnNamespaces.tvpn.portMappings` entry and point nginx at `192.168.15.1:<port>` (the namespace address, whitelisted); in-namespace services reach Transmission's RPC at `192.168.15.1:9091`. See `transmission.nix` / `servarr.nix`.

### Public services (DNS & TLS)
- `tower` is the public-facing host; its dynamic IPv6 is published to the `nomath.org` Hetzner zone by `src/dns.nix`.
- A service declares its own label via the `dns.dynamicAAAA` option (e.g. `dns.dynamicAAAA = [ "radicle" ];`); `src/dns.nix` collects every label through the module system and syncs the AAAA records. Don't hardcode record lists in `dns.nix`.
- For HTTPS: `services.nginx.enable`, ACME (`security.acme.acceptTerms` + `defaults.email`), `forceSSL`/`enableACME` on the vhost, open firewall 80/443, and persist `/var/lib/acme`.

## Active Issues
- HTTP/2 is force-disabled on every nginx vhost (`src/nginx-http2-workaround.nix`) as a workaround for CVE-2026-123633 / CVE-2026-123007 (nginx HTTP/2 RCE, fixed in 1.30.7 / 1.31.9). **Remove that file once the nixpkgs pin ships nginx >= 1.30.7** (check `nix-instantiate --eval -A config.systems.tower.config.services.nginx.package.version`).
<!-- List any known issues or ongoing work here -->
- 1&1 delegates a *dynamic* IPv6 prefix (new on every PPPoE reconnect), so LAN addresses renumber. To eliminate renumbering churn entirely, a stable ULA + NPTv6 (or a static PD, if 1&1 offers one) would be needed.
- `nixos-option` does not work against this eval tree (it assumes a flake / plain NixOS config). Make it work, or lean on the eval-only equivalent: `nix-instantiate --eval --read-write-mode -A config.systems.<host>.config.<option>`.

## Quick Commands

Run eval/build **inside the devshell** (`.envrc` = `use nix`, or `nix-shell`), which provides `agenix`, `colmena` and `npins`. Evaluation needs no secrets (no GPG).

### Build a system
```bash
nix-build -A config.systems.<system>.config.system.build.toplevel
```

### Fast verify (eval only, no build)
`default.nix` is a function with defaults, so `-A` paths start at its result (`config`, `pkgs`, `lib`, …). Pass `--read-write-mode` to `nix-instantiate --eval` so freshly added/rekeyed secret files are picked up.
```bash
nix-instantiate --eval --read-write-mode -A config.systems.<system>.config.system.build.toplevel.drvPath
nix-instantiate --eval --read-write-mode --json -A config.systems.<system>.config.services.<svc>.enable
```
- Evaluating the **whole** toplevel forces every module — it pulls unfree packages (`minecraft-server`, `replace`; a raw `nix-build`/`nix-instantiate` then needs `NIXPKGS_ALLOW_UNFREE=1`). To check a change without that, eval the specific attribute, not the toplevel: `…config.systemd.services.<svc>`, `…config.systemd.mounts`, `…config.fileSystems."/path"`.

### Deploy a system
Deploy with colmena (below). Reminder (see *Persistence*): `state.directories` / persistence / secret-content / DynamicUser changes only fully apply on a **reboot**. To deploy by hand: `nix-copy-closure --to root@<host> "$sys"` → `ssh … nix-env -p /nix/var/nix/profiles/system --set "$sys"` → `ssh … "$sys"/bin/switch-to-configuration switch` (or `boot` to only set the next-boot default).

### Deploy with colmena
`hive.nix` (plain Nix, no flakes) turns every `config.systems.<name>` into a colmena node with the identical module list (same toplevel drv as `nix-build -A config.systems.<name>…`). The devshell's `colmena` wrapper (`src/colmena.nix`) adds `-f hive.nix`, because colmena otherwise prefers the `flake.nix`. Nodes target `root@<name>`; x1e deploys itself with `colmena apply-local --sudo`.
```bash
colmena apply --on tower            # or: build, apply boot, apply --on @tag
colmena eval -E '{ nodes, ... }: nodes.tower.config.services.transmission.enable'
```
Secrets need no extra step: agenix ships them rekeyed in the closure.

## Notes
<!-- Add project-specific notes, decisions, or context here -->

## References
- NixOS Manual: https://nixos.org/manual/nixos/stable/
- NixOS Options: https://search.nixos.org/options
- Systemd Network: https://www.freedesktop.org/software/systemd/man/systemd.network.html

---
*Last updated: 2026-07-05*
