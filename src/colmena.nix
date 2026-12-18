{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Colmena copies closures with the legacy nix-copy-closure unless the hive
  # is a flake. That ships paths one by one, which crawls on closures with
  # many small paths (e.g. the ~30k .drv files src/vulnix.nix adds after a
  # nixpkgs bump). The patch makes it always use `nix copy --to ssh-ng://`
  # (batched, parallel); set COLMENA_LEGACY_COPY=1 to go back.
  colmena = "${
    pkgs.colmena.overrideAttrs (old: {
      patches = old.patches or [ ] ++ [ ./colmena/nix3-copy.patch ];
    })
  }/bin/colmena";
  repo = toString config._outPath;
in
{
  # Colmena deploys the hive in ./hive.nix. Unless told otherwise, colmena
  # searches upwards for flake.nix *or* hive.nix and picks the flake, whose
  # evaluation is pure and copies the whole repository to the store; point
  # it at the hive instead.
  #
  # Colmena has no deploy hooks, so the wrapper also keeps the per-host jj
  # bookmarks at what each host runs: after an `apply`/`apply-local` with goal
  # switch or boot succeeds, every deployed node's bookmark is set to the
  # revision deployed -- @, or @- if @ is empty. Only forwards: a bookmark
  # that would move backwards or sideways (a rollback) is left alone, with a
  # warning. --on takes node names and globs; @tags are not resolved.
  devShell.packages = [
    (pkgs.writeShellScriptBin "colmena" ''
      for arg; do
        case $arg in
          -f | --config | --config=*) exec ${colmena} "$@" ;;
        esac
      done

      cmd= goal= on= node=
      prev=
      for arg; do
        case $prev in
          --on) on=$arg ;;
          --node) node=$arg ;;
        esac
        case $arg in
          --on=*) on=''${arg#--on=} ;;
          --node=*) node=''${arg#--node=} ;;
          apply | apply-local) [ -z "$cmd" ] && cmd=$arg ;;
          build | push | switch | boot | test | dry-activate | upload-keys)
            [ -n "$cmd" ] && goal=$arg ;;
        esac
        prev=$arg
      done
      if [ -z "$cmd" ]; then
        exec ${colmena} -f ${repo}/hive.nix "$@"
      fi
      if [ -z "$goal" ]; then
        goal=switch
        for arg; do [ "$arg" = --reboot ] && goal=boot; done
      fi
      case $goal in
        switch | boot) ;;
        *) exec ${colmena} -f ${repo}/hive.nix "$@" ;;
      esac

      # jj as the invoking user under `sudo colmena …`: as root it has no
      # identity and leaves root-owned files in .jj/ and .git/.
      jj() {
        if [ "$(id -u)" = 0 ] && [ -n "''${SUDO_USER-}" ]; then
          ${pkgs.util-linux}/bin/runuser -u "$SUDO_USER" -- \
            env HOME="$(${pkgs.getent}/bin/getent passwd "$SUDO_USER" | cut -d: -f6)" \
            ${pkgs.jujutsu}/bin/jj "$@"
        else
          ${pkgs.jujutsu}/bin/jj "$@"
        fi
      }

      # The revision deployed, fixed before the deploy reads the files.
      rev=$(jj -R ${repo} log --no-graph \
        -r 'coalesce(@ ~ empty(), @-)' -T commit_id 2>/dev/null)

      ${colmena} -f ${repo}/hive.nix "$@" || exit

      nodes=()
      if [ "$cmd" = apply-local ]; then
        nodes=("''${node:-$(${pkgs.hostname}/bin/hostname)}")
      else
        IFS=, read -ra patterns <<<"''${on:-*}"
        for name in ${lib.escapeShellArgs (lib.attrNames config.systems)}; do
          for pattern in "''${patterns[@]}"; do
            case $pattern in
              @*) echo "colmena: not advancing bookmarks of $pattern (tags are not resolved)" >&2 ;;
              *) [[ $name == $pattern ]] && { nodes+=("$name"); break; } ;;
            esac
          done
        done
      fi
      if [ -n "$rev" ] && [ ''${#nodes[@]} -gt 0 ]; then
        jj -R ${repo} bookmark set -r "$rev" "''${nodes[@]}" \
          || echo "colmena: deployed, but did not advance bookmarks ''${nodes[*]}" >&2
      fi
    '')
  ];
}
