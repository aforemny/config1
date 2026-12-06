{
  # Workspaces on top of niri: kitty spawns at the workspace's directory.
  # - state: we maintain $XDG_RUNTIME_DIR/niri-cwd/<workspace_id>
  # - kitty-here: kitty starts there (Mod+Shift+Return)
  # - niri-workspace-set-dir: Mod+G writes it
  # - niri-workspace-cwd: reports it (caelestia bar)
  nixosModules.niri-workspace =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.niri;

      kitty-here = pkgs.writeShellApplication {
        name = "kitty-here";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          statedir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/niri-cwd"
          dir=""
          ws=$(niri msg --json workspaces 2>/dev/null \
            | jq -r '.[] | select(.is_focused) | .id // empty' 2>/dev/null || true)
          if [ -n "$ws" ] && [ -r "$statedir/$ws" ]; then
            dir=$(cat "$statedir/$ws" 2>/dev/null || true)
          fi
          [ -d "$dir" ] || dir="$HOME"
          exec ${lib.getExe config.programs.kitty.package} --directory "$dir" "$@"
        '';
      };

      niri-workspace-set-dir = pkgs.writeShellApplication {
        name = "niri-workspace-set-dir";
        runtimeInputs = [
          pkgs.fuzzel
          pkgs.jq
          pkgs.findutils
          pkgs.coreutils
        ];
        text = ''
          statedir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/niri-cwd"
          mkdir -p "$statedir"

          ws=$(niri msg --json workspaces 2>/dev/null \
            | jq -r '.[] | select(.is_focused) | .id // empty' 2>/dev/null || true)
          [ -n "$ws" ] || exit 0

          mapfile -t cands < <(
            {
              printf '%s\n' "$HOME"
              find "$HOME" -mindepth 1 -maxdepth 2 -type d -not -path '*/.*' 2>/dev/null
            } | sort -u
          )
          disp=()
          for c in "''${cands[@]}"; do
            disp+=("''${c/#"$HOME"/\~}")
          done

          sel=$(printf '%s\n' "''${disp[@]}" | fuzzel --dmenu --prompt 'workspace dir ▸ ' || true)
          [ -n "$sel" ] || exit 0

          # shellcheck disable=SC2088  # literal ~ in case patterns, matched not expanded
          case $sel in
            '~') dir=$HOME ;;
            '~/'*) dir="$HOME/''${sel#'~/'}" ;;
            /*) dir=$sel ;;
            *) dir="$HOME/$sel" ;;
          esac

          printf '%s\n' "$dir" > "$statedir/$ws"
        '';
      };

      niri-workspace-cwd = pkgs.writeShellApplication {
        name = "niri-workspace-cwd";
        runtimeInputs = [
          cfg.package
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          statedir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/niri-cwd"
          dir=
          ws=$(niri msg --json workspaces 2>/dev/null \
            | jq -r '.[] | select(.is_focused) | .id // empty' 2>/dev/null || true)
          if [ -n "$ws" ] && [ -r "$statedir/$ws" ]; then
            dir=$(cat "$statedir/$ws")
          fi
          printf '%s\n' "''${dir:-$HOME}"
        '';
      };
    in
    lib.mkIf cfg.enable {
      systemd.user.services.caelestia.path = [ niri-workspace-cwd ];
      programs.niri.config.settings.binds = {
        "Mod+Shift+Return" = {
          _attrs.hotkey-overlay-title = "Open a Terminal: kitty";
          spawn = "${lib.getExe kitty-here}";
        };
        "Mod+G" = {
          _attrs.hotkey-overlay-title = "Set Workspace Directory: fuzzel";
          spawn = "${lib.getExe niri-workspace-set-dir}";
        };
      };
    };
}
