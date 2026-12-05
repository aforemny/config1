# Task runner for this NixOS config. Run inside the dev shell (direnv / nix-shell).
# `just` with no recipe lists them all. HOST is a system name (see `just hosts`).

# List recipes.
default:
    @just --list

# Names of all configured systems.
hosts:
    @nix-instantiate --eval --read-write-mode -E 'builtins.attrNames (import ./. {}).config.systems'

# Build a host's toplevel system closure.
build HOST:
    nix-build -A config.systems.{{HOST}}.config.system.build.toplevel

# Fast eval-only check of a host (forces the toplevel derivation, no build).
drv HOST:
    nix-instantiate --eval --read-write-mode \
      -A config.systems.{{HOST}}.config.system.build.toplevel.drvPath

# Evaluate one option path of a host, e.g. `just eval tower services.nginx.enable`.
eval HOST ATTR:
    nix-instantiate --eval --read-write-mode --json \
      -A config.systems.{{HOST}}.config.{{ATTR}}

# Eval-check every host's toplevel derivation (fast; catches eval breakage fleet-wide).
check:
    nix-instantiate --eval --read-write-mode --strict -E 'let c = (import ./. {}).config; in builtins.mapAttrs (_: s: s.config.system.build.toplevel.drvPath) c.systems'

# Deploy a host with colmena (switch). Use `deploy-boot` to only set the next boot.
deploy HOST:
    colmena apply --on {{HOST}}

# Deploy a host but only set it as the next-boot default (no live switch).
deploy-boot HOST:
    colmena apply boot --on {{HOST}}

# Deploy this workstation (x1e) to itself.
deploy-local:
    colmena apply-local --sudo

# Format the tree with treefmt/nixfmt.
fmt:
    treefmt

# Update npins-pinned dependencies (optionally a single one: `just update nixpkgs`).
update *PIN:
    npins update {{PIN}}

# Rekey all agenix secrets (needs the master identity ~/.ssh/id_ed25519).
rekey:
    agenix rekey
