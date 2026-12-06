{ config, sources, ... }:
let
  inherit (config) wrapperModules;
in
{
  nixosModules.niri-agents =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.niri;
      niri = wrapperModules.niri.extend { inherit pkgs; };

      # Mod+A: fuzzel picker for every claude session
      claudeSwitch = pkgs.writeShellApplication {
        name = "claude-switch";
        runtimeInputs = [
          pkgs.fuzzel
          pkgs.jq
          pkgs.coreutils
          pkgs.claude-agents
        ];
        text = ''
          mapfile -t rows < <(
            claude-agents 2>/dev/null \
              | jq -r 'sort_by(.wsId, .cwd)[]
                       | [ (.windowId | tostring), (.state // "unknown"),
                           (.title // "claude"), (.cwd // "") ] | @tsv' \
                2>/dev/null || true
          )
          [ "''${#rows[@]}" -gt 0 ] || exit 0

          labels=()
          declare -A window_of
          for row in "''${rows[@]}"; do
            IFS=$'\t' read -r wid state title cwd <<<"$row" || true
            [ -n "$wid" ] || continue
            # herdr-core's OSC 7501 states.
            case $state in
              working) glyph="◐" ;;
              blocked) glyph="×" ;;
              done) glyph="✓" ;;
              idle) glyph="○" ;;
              error) glyph="!" ;;
              *) glyph="·" ;;
            esac
            label="$glyph $state  $title"
            [ -n "$cwd" ] && label="$label  —  ''${cwd/#"$HOME"/\~}"
            labels+=("$label")
            window_of["$label"]=$wid
          done
          [ "''${#labels[@]}" -gt 0 ] || exit 0

          sel=$(printf '%s\n' "''${labels[@]}" | fuzzel --dmenu --prompt 'agent ▸ ' || true)
          [ -n "$sel" ] || exit 0
          wid=''${window_of["$sel"]:-}
          [ -n "$wid" ] || exit 0

          niri msg action focus-window --id "$wid"
        '';
      };
    in
    {
      config = lib.mkMerge [
        (lib.mkIf cfg.enable (
          lib.mkMerge [
            {
              programs.niri.config = lib.mkMerge [
                {
                  settings = {
                    binds = {
                      "Mod+A" = {
                        _attrs.hotkey-overlay-title = "Focus an Agent Session: fuzzel";
                        spawn = "${lib.getExe claudeSwitch}";
                      };
                    };
                  };
                }
              ];
            }
          ]
        ))
      ];
    };
  # `claude-agents`: the herdr-core (`hc`) sessions that are on screen, each
  # joined to the niri window showing it. Read by the caelestia workspace
  # widget and by Mod+A. Output: a JSON array of
  #   { state, title, kind, cwd, wsId, windowId }
  #
  # The window is not recorded anywhere: the agent runs under the herdr-core
  # daemon, and a terminal window only shows it through an `hc attach <t>`
  # client. So find every running `hc attach` client and walk up its parent
  # processes to the one that owns a niri window (the terminal emulator).
  # Sessions with no attached window (detached, attached over SSH, or via the
  # bare `hc` picker, whose command line does not name the terminal) are left
  # out.
  overlays.claude-agents = _: super: {
    claude-agents = super.writeShellApplication {
      name = "claude-agents";
      runtimeInputs = [
        super.jq
        super.coreutils
      ];
      text = ''
        windows=$(niri msg --json windows 2>/dev/null || echo '[]')

        declare -A window_of_pid
        while IFS=$'\t' read -r pid id; do
          window_of_pid[$pid]=$id
        done < <(jq -r '.[] | select(.pid != null) | "\(.pid)\t\(.id)"' <<<"$windows")

        # The terminal an `hc attach` command line names: the first operand
        # (--history takes a value). Remote `machine/t7` ones are not local.
        attach_target() {
          local arg skip=
          for arg in "''${@:3}"; do
            if [ -n "$skip" ]; then skip=; continue; fi
            case $arg in
              --history) skip=1 ;;
              -*) ;;
              */*) return 1 ;;
              *) printf '%s' "$arg"; return 0 ;;
            esac
          done
          return 1
        }

        # The niri window a process is shown in: its nearest ancestor that
        # owns a window.
        window_of() {
          local pid=$1 stat
          while [ "$pid" -gt 1 ]; do
            if [ -n "''${window_of_pid[$pid]:-}" ]; then
              printf '%s' "''${window_of_pid[$pid]}"
              return 0
            fi
            stat=$(<"/proc/$pid/stat") || return 1
            stat=''${stat##*) } # past "pid (comm) ", comm may hold spaces
            read -r _ pid _ <<<"$stat"
          done
          return 1
        }

        # terminal -> window, for every `hc attach` client of this user; if
        # several windows show one terminal, the newest client (highest pid,
        # in practice) wins.
        attached=()
        for cmdline in /proc/[0-9]*/cmdline; do
          [ -O "$cmdline" ] || continue
          mapfile -d "" -t argv <"$cmdline" 2>/dev/null || continue
          [ "''${#argv[@]}" -ge 2 ] && [ "''${argv[0]##*/}" = hc ] && [ "''${argv[1]}" = attach ] || continue
          pid=''${cmdline#/proc/}
          pid=''${pid%/cmdline}
          target=$(attach_target "''${argv[@]}") || continue
          wid=$(window_of "$pid") || continue
          attached+=("$pid"$'\t'"$target"$'\t'"$wid")
        done
        attached_json=$(
          printf '%s\n' "''${attached[@]}" \
            | sort -n \
            | jq -R -s '
                split("\n") | map(select(. != "") | split("\t"))
                | map({ key: .[1], value: (.[2] | tonumber) }) | from_entries'
        )

        # `hc ls` reports status as a bare string and omits the title; `hc get`
        # gives the full record (a status object + the title), so list the
        # addresses and fetch each.
        mapfile -t addrs < <(
          (hc ls --json 2>/dev/null || echo '{}') \
            | jq -r '(.terminals // [])[].address' 2>/dev/null || true
        )
        {
          for a in "''${addrs[@]}"; do
            [ -n "$a" ] || continue
            hc get "$a" --json 2>/dev/null || true
          done
        } \
          | jq -cs --argjson windows "$windows" --argjson attached "$attached_json" '
              [ .[]
                | ($attached[.address] // (if .name then $attached[.name] else null end)) as $wid
                | select($wid != null)
                | (($windows | map(select(.id == $wid)))[0]) as $w
                | select($w != null)
                | {
                    state: (if (.reported // false) then (.status.state // "unknown") else "unknown" end),
                    title: (.title // ((.cwd // "") | split("/") | last)),
                    kind: (.status.kind // null),
                    cwd: (.cwd // ""),
                    wsId: $w.workspace_id,
                    windowId: $wid
                  }
              ]' 2>/dev/null \
          || echo '[]'
      '';
    };
  };
}
