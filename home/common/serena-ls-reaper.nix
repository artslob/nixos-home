# Stop the rust-analyzer of a Serena MCP server that has been idle for a while.
#
# Every Claude Code session runs its own Serena MCP server (~/onside/recepies, README "Serena"), and Serena keeps a
# rust-analyzer for the checkout until the session ends: 6-8 GB each, also in sessions that sit idle for hours.
# Serena 2.1.0 has no setting to stop it when idle; upstream asks for one in oraios/serena#2250. Delete this module
# once Serena has it.
#
# Every 5 minutes the timer runs serena-ls-reaper. It stops each rust-analyzer whose parent is a
# `serena start-mcp-server` whose log (~/.serena/logs/<start date>/mcp_<time>_<serena pid>.txt) has not been written
# for SERENA_LS_IDLE_MINUTES. Serena notices the exit (its stdout reader thread ends) and starts a new rust-analyzer
# on the next symbol tool call (LanguageServerManager._ensure_functional_ls), so the first call after a stop waits
# about a minute while rust-analyzer indexes again. Zed's and other rust-analyzers are left alone.
#
# The idle signal is Serena's log: it writes INFO lines for every tool call. With `log_level` above 20 (INFO) in
# ~/.serena/serena_config.yml, active sessions would look idle.
#
# Run it by hand: `serena-ls-reaper --dry-run` lists Serena's rust-analyzers and what it would stop.
# What it stopped: `journalctl --user -u serena-ls-reaper`.
{ pkgs, ... }:
let
  idleMinutes = 30;

  reaper = pkgs.writeShellApplication {
    name = "serena-ls-reaper";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      procps
    ];
    text = ''
      limit_min="''${SERENA_LS_IDLE_MINUTES:-${toString idleMinutes}}"
      logs_dir="$HOME/.serena/logs"
      dry_run=false
      case "''${1:-}" in
        --dry-run) dry_run=true ;;
        "") ;;
        *)
          echo "usage: serena-ls-reaper [--dry-run]" >&2
          exit 2
          ;;
      esac
      if ! [[ $limit_min =~ ^[0-9]+$ ]]; then
        echo "SERENA_LS_IDLE_MINUTES must be whole minutes, got '$limit_min'" >&2
        exit 2
      fi

      # Resident memory of a process in MB; fails if the process is gone.
      rss_mb() {
        local key val _rest
        while read -r key val _rest; do
          if [[ $key == VmRSS: ]]; then
            echo "$((val / 1024))"
            return
          fi
        done <"/proc/$1/status"
        return 1
      }

      now=$(date +%s)
      # -x: exact name, so rust-analyzer's proc-macro server (comm "rust-analyzer-p") is not matched.
      mapfile -t pids < <(pgrep -x rust-analyzer || true)
      for pid in "''${pids[@]}"; do
        # A process may exit at any point below: then skip it.
        stat=$(cat "/proc/$pid/stat" 2>/dev/null) || continue
        # Fields after the ")" that ends the command name: state, ppid, ...
        read -r _state ppid _rest <<<"''${stat##*) }"
        parent=$(tr '\0' ' ' 2>/dev/null <"/proc/$ppid/cmdline") || continue
        [[ $parent == *serena* && $parent == *start-mcp-server* ]] || continue

        cwd=$(readlink "/proc/$pid/cwd" 2>/dev/null) || cwd="?"
        # Newest log of this Serena pid: an older log can carry the same, reused pid.
        log=$(find "$logs_dir" -name "mcp_*_''${ppid}.txt" -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | cut -d' ' -f2-) || true
        if [[ -z $log ]]; then
          echo "skip rust-analyzer $pid ($cwd): no log mcp_*_''${ppid}.txt of its Serena in $logs_dir"
          continue
        fi
        mtime=$(stat -c %Y "$log") || continue
        idle_min=$(((now - mtime) / 60))
        rss=$(rss_mb "$pid" 2>/dev/null) || continue
        info="rust-analyzer $pid of Serena $ppid in $cwd: $rss MB, Serena idle $idle_min min (limit $limit_min)"

        if ((idle_min < limit_min)); then
          if $dry_run; then echo "keep $info"; fi
          continue
        fi
        if $dry_run; then
          echo "would stop $info"
          continue
        fi
        # Children first (proc-macro server, cargo), then rust-analyzer itself.
        pkill -TERM -P "$pid" || true
        if kill -TERM "$pid" 2>/dev/null; then
          echo "stopped $info"
        fi
      done
    '';
  };
in
{
  home.packages = [ reaper ];

  systemd.user.services.serena-ls-reaper = {
    Unit.Description = "Stop rust-analyzer of Serena MCP servers idle for ${toString idleMinutes} min";
    Service = {
      Type = "oneshot";
      ExecStart = "${reaper}/bin/serena-ls-reaper";
    };
  };

  systemd.user.timers.serena-ls-reaper = {
    Unit.Description = "Run serena-ls-reaper every 5 minutes";
    # Wall-clock schedule: unlike OnUnitActiveSec=, it needs no first activation to start repeating.
    Timer.OnCalendar = "*:0/5";
    Install.WantedBy = [ "timers.target" ];
  };
}
