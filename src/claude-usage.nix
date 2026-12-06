{
  overlays.claude-usage = _: super: {
    claude-usage = super.writeShellApplication {
      name = "claude-usage";
      runtimeInputs = [
        super.curl
        super.jq
        super.coreutils
      ];
      text = ''
        creds="''${HOME}/.claude/.credentials.json"
        fail() { echo '{"ok":false}'; exit 0; }
        [ -r "$creds" ] || fail

        tok=$(jq -r '.claudeAiOauth.accessToken // empty' "$creds" 2>/dev/null || true)
        [ -n "$tok" ] || fail

        # Skip a guaranteed-401 call if the stored token is already expired
        # (expiresAt is epoch milliseconds). If exp is non-numeric/empty/0 the
        # numeric test errors or is false, so we fall through and try the call.
        exp=$(jq -r '.claudeAiOauth.expiresAt // 0' "$creds" 2>/dev/null || echo 0)
        now=$(( $(date +%s) * 1000 ))
        if [ "$exp" -gt 0 ] 2>/dev/null && [ "$exp" -le "$now" ] 2>/dev/null; then
          fail
        fi

        resp=$(curl -sS --max-time 8 https://api.anthropic.com/api/oauth/usage \
          -H "Authorization: Bearer $tok" \
          -H "anthropic-beta: oauth-2025-04-20" \
          -H "anthropic-version: 2023-06-01" 2>/dev/null || true)
        [ -n "$resp" ] || fail

        printf '%s' "$resp" | jq -c '
          # utilization is already a 0-100 percentage; round to 0.1. null (e.g.
          # an inactive five_hour window) stays null -> the widget shows "?".
          def pct(u): if u == null then null else ((u * 10) | round) / 10 end;
          # resets_at is an ISO-8601 UTC string ("...T08:00:00.1623+00:00");
          # take the whole-second prefix and parse to epoch seconds, which is
          # what the widget expects. null/non-string -> null.
          def epoch(s):
            if (s | type) != "string" then null
            else (try ((s[0:19] + "Z") | fromdateiso8601) catch null) end;
          {
            ok: true,
            session: pct(.five_hour.utilization_precise // .five_hour.utilization),
            weekly: pct(.seven_day.utilization_precise // .seven_day.utilization),
            sessionResets: epoch(.five_hour.resets_at),
            weeklyResets: epoch(.seven_day.resets_at),
            status: (.indicator // .status // null)
          }
        ' 2>/dev/null || fail
      '';
    };
  };
}
