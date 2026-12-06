{
  overlays.caelestia-shell = _: super: {
    caelestia-shell = super.caelestia-shell.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        cp ${/home/aforemny/s/caelestia/bar/Running.qml} modules/bar/components/Running.qml
        cp ${/home/aforemny/s/caelestia/bar/NiriWorkspaces.qml} modules/bar/components/NiriWorkspaces.qml
        cp ${/home/aforemny/s/caelestia/services/NiriData.qml} services/NiriData.qml
        cp ${/home/aforemny/s/caelestia/services/ClaudeData.qml} services/ClaudeData.qml
        cp ${/home/aforemny/s/caelestia/bar/ClaudeUsage.qml} modules/bar/components/ClaudeUsage.qml
        cp ${/home/aforemny/s/caelestia/services/ClaudeUsageData.qml} services/ClaudeUsageData.qml

        substituteInPlace modules/bar/Bar.qml \
          --replace-fail 'role: "id"' 'role: "id"

            DelegateChoice {
                roleValue: "running"
                delegate: EntryWrapper {
                    Running {
                        objectName: "taskbarRunning"
                    }
                }
            }
            DelegateChoice {
                roleValue: "niriWorkspaces"
                delegate: EntryWrapper {
                    NiriWorkspaces {
                        objectName: "taskbarNiriWorkspaces"
                        screen: root.screen
                    }
                }
            }
            DelegateChoice {
                roleValue: "claudeUsage"
                delegate: EntryWrapper {
                    ClaudeUsage {
                        objectName: "taskbarClaudeUsage"
                    }
                }
            }'

        # Fix the ~dragThreshold-px dead zone around the screen edges under niri.
        # The "drawers" layer-shell surface spans the whole screen and keeps an
        # input-capturing border (for drag-from-edge panel reveals) whose width is
        # the panels' dragThreshold. Upstream drops that border whenever the active
        # workspace has a window -- but it detects that through Hyprland IPC, which
        # is empty under niri, so the border stays live forever and eats clicks near
        # every edge. Inject a niri equivalent (NiriData, installed above) right
        # before the Hyprland check, using the same per-output "active workspace has
        # a window" test. --replace-fail so an upstream rewrite of the condition
        # fails the build loudly rather than silently reinstating the dead zone.
        substituteInPlace modules/drawers/ContentWindow.qml \
          --replace-fail 'if (monitor?.lastIpcObject.specialWorkspace?.name || monitor?.activeWorkspace?.lastIpcObject.windows > 0)' 'if (NiriData.workspaces.some(w => w.output === screen.name && w.is_active && w.active_window_id !== null))
            return 0; // niri: drop edge drag-reveal mask when this output has a window (see caelestia-shell-running.nix)

        if (monitor?.lastIpcObject.specialWorkspace?.name || monitor?.activeWorkspace?.lastIpcObject.windows > 0)'
      '';
    });
  };
}
