#!/system/bin/sh
# Orion Kernel Tweaks — persistent crash & system logger
# Captures kernel log (/dev/kmsg), Android crash/system/events + radio logcat,
# and lightweight periodic health snapshots to /data/adb/orion_logs/.
# Does NOT rely on /sys/fs/pstore (which is often empty after hard resets).
#
# Usage: sh logger.sh [start|stop|status|export|clear]

case "$0" in
  */*) MODDIR=${0%/*} ;;
  *) MODDIR=/data/adb/modules/orion_kernel_tweaks ;;
esac
MODDIR=$(CDPATH= cd -- "$MODDIR" 2>/dev/null && pwd || echo /data/adb/modules/orion_kernel_tweaks)
LOGROOT=/data/adb/orion_logs
BOOTLOG=$LOGROOT/boot_history.log
LAST_BOOTID=$LOGROOT/last_boot_id
STATE=$LOGROOT/active_session
PIDFILE=/data/adb/orion_logger.pids
EXPORT_DIR=/sdcard/Download
MAX_SESSIONS=5
KMSG_MAX_BYTES=8388608     # 8 MB (+ kmsg.prev.log => max ~16 MB)
SNAP_MAX_BYTES=2097152     # 2 MB (+ snapshot.prev.log => max ~4 MB)
SNAP_INTERVAL=30           # seconds

ensure_logroot() {
  mkdir -p "$LOGROOT"
}

pid_matches_logger() {
  p=$1
  [ -n "$p" ] && [ -r "/proc/$p/cmdline" ] || return 1
  cmd=$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null)
  case "$cmd" in
    *logger.sh*|*logcat*|*/dev/kmsg*|*dmesg*) return 0 ;;
    *) return 1 ;;
  esac
}

is_running() {
  [ -f "$PIDFILE" ] || return 1
  alive=0
  while read -r p; do
    if pid_matches_logger "$p"; then
      alive=1
      break
    fi
  done < "$PIDFILE"
  [ "$alive" = 1 ]
}

# Launch a command in a detached, init-reparented session that ignores SIGHUP
# and records its own real PID into $PIDFILE before exec'ing the target binary.
# Args: <outfile_or_empty> <cmd> [args...]
spawn_detached() {
  _out=$1
  shift
  _setsid=""
  command -v setsid >/dev/null 2>&1 && _setsid="setsid"
  (
    if [ -n "$_out" ]; then
      $_setsid sh -c '
        trap "" HUP
        for cg in /sys/fs/cgroup/cgroup.procs /acct/cgroup.procs /dev/freezer/cgroup.procs; do
          [ -w "$cg" ] && echo "$$" > "$cg" 2>/dev/null || true
        done
        pidf=$1; outf=$2; shift 2
        echo "$$" >> "$pidf"
        exec "$@" </dev/null >>"$outf" 2>/dev/null
      ' _ "$PIDFILE" "$_out" "$@" </dev/null >/dev/null 2>&1 &
    else
      $_setsid sh -c '
        trap "" HUP
        for cg in /sys/fs/cgroup/cgroup.procs /acct/cgroup.procs /dev/freezer/cgroup.procs; do
          [ -w "$cg" ] && echo "$$" > "$cg" 2>/dev/null || true
        done
        pidf=$1; shift
        echo "$$" >> "$pidf"
        exec "$@" </dev/null >/dev/null 2>&1
      ' _ "$PIDFILE" "$@" </dev/null >/dev/null 2>&1 &
    fi
  ) </dev/null >/dev/null 2>&1
}

stop_logger() {
  # Collect tracked PIDs plus any orphan strictly referencing $LOGROOT or _monitor
  targets=""
  if [ -f "$PIDFILE" ]; then
    while read -r p; do
      if pid_matches_logger "$p"; then
        targets="$targets $p"
      fi
    done < "$PIDFILE"
  fi
  for pf in /proc/[0-9]*/cmdline; do
    p=${pf#/proc/}
    p=${p%/cmdline}
    [ "$p" = "$$" ] && continue
    [ -r "$pf" ] || continue
    cmd=$(tr '\0' ' ' < "$pf" 2>/dev/null)
    case "$cmd" in
      *"$LOGROOT/"*|*"logger.sh _monitor"*|*"logger.sh _logcat"*)
        targets="$targets $p"
        ;;
    esac
  done
  if [ -n "$targets" ]; then
    for p in $targets; do
      kill "$p" 2>/dev/null || true
    done
    sleep 1
    for p in $targets; do
      if [ -r "/proc/$p/cmdline" ]; then
        kill -9 "$p" 2>/dev/null || true
      fi
    done
  fi
  rm -f "$PIDFILE" "$STATE"
  sync 2>/dev/null || true
  echo "Logger stopped"
}

count_alive_pids() {
  cnt=0
  if [ -f "$PIDFILE" ]; then
    while read -r p; do
      if pid_matches_logger "$p"; then
        cnt=$((cnt + 1))
      fi
    done < "$PIDFILE"
  fi
  echo "$cnt"
}

capture_previous_boot() {
  ts=$(date '+%Y%m%d_%H%M%S')
  dest="$LOGROOT/previous_boot_\${ts}"
  found=0
  for f in /sys/fs/pstore/* /proc/last_kmsg; do
    [ -f "$f" ] || continue
    [ "$found" = 1 ] || mkdir -p "$dest"
    found=1
    cp -f "$f" "$dest/\${f##*/}" 2>/dev/null || true
  done
  if [ "$found" = 1 ]; then
    {
      echo "captured=$(date '+%Y-%m-%d %H:%M:%S')"
      echo "kernel=$(uname -r)"
      echo "bootreason=$(getprop ro.boot.bootreason)"
    } > "$dest/metadata.txt"
    sync 2>/dev/null || true
  fi
}

record_boot_info() {
  ensure_logroot
  bid=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo unknown)
  prev=$(cat "$LAST_BOOTID" 2>/dev/null || echo "")
  if [ "$bid" != "$prev" ]; then
    capture_previous_boot
    echo "$bid" > "$LAST_BOOTID"
    pstore_list=$(ls /sys/fs/pstore 2>/dev/null | tr '\n' ' ')
    [ -n "$pstore_list" ] || pstore_list="empty"
    {
      echo "--- $(date '+%Y-%m-%d %H:%M:%S') ---"
      echo "boot_id=$bid"
      echo "kernel=$(uname -r)"
      echo "slot=$(getprop ro.boot.slot_suffix)"
      echo "ro.boot.bootreason=$(getprop ro.boot.bootreason)"
      echo "sys.boot.reason=$(getprop sys.boot.reason)"
      echo "sys.boot.reason.last=$(getprop sys.boot.reason.last)"
      echo "pstore_bonus=$pstore_list"
    } >> "$BOOTLOG"
  fi
}

prune_sessions() {
  count=$(ls -1d "$LOGROOT"/session_* 2>/dev/null | wc -l | tr -d ' ')
  [ -n "$count" ] || count=0
  if [ "$count" -gt "$MAX_SESSIONS" ]; then
    drop=$((count - MAX_SESSIONS))
    ls -1d "$LOGROOT"/session_* 2>/dev/null | sort | head -n "$drop" | while read -r d; do
      [ -n "$d" ] && rm -rf "$d"
    done
  fi
  old=$(ls -1d "$LOGROOT"/previous_boot_* 2>/dev/null | wc -l | tr -d ' ')
  [ -n "$old" ] || old=0
  if [ "$old" -gt "$MAX_SESSIONS" ]; then
    drop=$((old - MAX_SESSIONS))
    ls -1d "$LOGROOT"/previous_boot_* 2>/dev/null | sort | head -n "$drop" | while read -r d; do
      [ -n "$d" ] && rm -rf "$d"
    done
  fi
}

write_snapshot() {
  dir=$1
  snap="$dir/snapshot.log"
  {
    echo "=== $(date '+%Y-%m-%d %H:%M:%S') | up=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)s | load=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null) ==="
    awk '/MemTotal|MemAvailable|SwapTotal|SwapFree/{printf "%s=%s ", $1, $2} END{print ""}' /proc/meminfo 2>/dev/null
    b=/sys/class/power_supply/battery
    u=/sys/class/power_supply/usb
    echo "batt: cap=$(cat $b/capacity 2>/dev/null)% status=$(cat $b/status 2>/dev/null) temp=$(cat $b/temp 2>/dev/null) volt=$(cat $b/voltage_now 2>/dev/null) curr=$(cat $b/current_now 2>/dev/null) usb=$(cat $u/present 2>/dev/null) bypass=$(cat $b/bypass_charging 2>/dev/null)"
    hot=""
    for z in /sys/class/thermal/thermal_zone*; do
      t=$(cat "$z/temp" 2>/dev/null) || continue
      case "$t" in ''|*[!0-9-]*) continue ;; esac
      if [ "$t" -ge 40000 ]; then
        ty=$(cat "$z/type" 2>/dev/null || echo "${z##*/}")
        hot="${hot}${ty}=$((t / 1000))C "
      fi
    done
    [ -n "$hot" ] && echo "therm: $hot"
  } >> "$snap"

  # Rotate kmsg.log in-place (O_APPEND stays valid after truncation)
  if [ -f "$dir/kmsg.log" ]; then
    ksz=$(wc -c < "$dir/kmsg.log" 2>/dev/null | tr -d ' ')
    if [ "${ksz:-0}" -gt "$KMSG_MAX_BYTES" ]; then
      cp -f "$dir/kmsg.log" "$dir/kmsg.prev.log" 2>/dev/null || true
      : > "$dir/kmsg.log"
    fi
  fi
  if [ -f "$snap" ]; then
    ssz=$(wc -c < "$snap" 2>/dev/null | tr -d ' ')
    if [ "${ssz:-0}" -gt "$SNAP_MAX_BYTES" ]; then
      cp -f "$snap" "$dir/snapshot.prev.log" 2>/dev/null || true
      : > "$snap"
    fi
  fi
  # Commit recent pre-crash logs to flash so hard resets don't lose them
  sync 2>/dev/null || true
}

monitor_loop() {
  dir=$1
  [ -d "$dir" ] || exit 1
  trap "" HUP
  while true; do
    write_snapshot "$dir"
    sleep "$SNAP_INTERVAL"
  done
}

has_process() {
  needle=$1
  for pf in /proc/[0-9]*/cmdline; do
    [ -r "$pf" ] || continue
    cmd=$(tr '\0' ' ' < "$pf" 2>/dev/null)
    case "$cmd" in *"$needle"*) return 0 ;; esac
  done
  return 1
}

watchdog_loop() {
  dir=$1
  [ -d "$dir" ] || exit 1
  trap "" HUP
  while [ -d "$dir" ]; do
    if [ -r /dev/kmsg ]; then
      has_process "/dev/kmsg" || spawn_detached "$dir/kmsg.log" cat /dev/kmsg
    elif command -v dmesg >/dev/null 2>&1; then
      has_process "dmesg -w" || spawn_detached "$dir/kmsg.log" dmesg -w
    fi
    if command -v logcat >/dev/null 2>&1; then
      has_process "$dir/logcat_sys.log" || spawn_detached "" sh "$MODDIR/logger.sh" _logcat "$dir" "$dir/logcat_sys.log" 4096 3 -b main -b crash -b system -b events
      has_process "$dir/logcat_radio.log" || spawn_detached "" sh "$MODDIR/logger.sh" _logcat "$dir" "$dir/logcat_radio.log" 2048 2 -b radio
    fi
    has_process "logger.sh _monitor $dir" || spawn_detached "" sh "$MODDIR/logger.sh" _monitor "$dir"
    sleep 15
  done
}

logcat_runner() {
  dir=$1
  out=$2
  rot_kb=$3
  rot_cnt=$4
  shift 4
  trap "" HUP
  i=0
  while [ "$i" -lt 20 ]; do
    [ "$(getprop init.svc.logd 2>/dev/null)" = "running" ] && break
    sleep 1
    i=$((i + 1))
  done
  err="$dir/logcat_err.log"
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] starting logcat ($*) -> $out (logd=$(getprop init.svc.logd 2>/dev/null))" >> "$err"
  # Keep stderr so any permission, SELinux, or flag failure is recorded.
  exec logcat "$@" -v threadtime -f "$out" -r "$rot_kb" -n "$rot_cnt" </dev/null >/dev/null 2>>"$err"
}

start_logger() {
  ensure_logroot
  record_boot_info
  if is_running; then
    pid_count=$(count_alive_pids)
    if ! has_process "logger.sh _watchdog"; then
      active_dir=$(cat "$STATE" 2>/dev/null)
      [ -d "$active_dir" ] && spawn_detached "" sh "$MODDIR/logger.sh" _watchdog "$active_dir"
    fi
    echo "Logger already running ($pid_count PIDs, watchdog checked, $(cat "$STATE" 2>/dev/null))"
    return 0
  fi
  rm -f "$PIDFILE"
  ts=$(date '+%Y%m%d_%H%M%S')
  dir="$LOGROOT/session_${ts}"
  mkdir -p "$dir" || { echo "Error: cannot create $dir" >&2; return 1; }
  echo "$dir" > "$STATE"
  {
    echo "started=$(date '+%Y-%m-%d %H:%M:%S')"
    echo "kernel=$(uname -r)"
    echo "ro.boot.bootreason=$(getprop ro.boot.bootreason)"
    echo "sys.boot.reason=$(getprop sys.boot.reason)"
    echo "ro.build.display.id=$(getprop ro.build.display.id)"
  } > "$dir/session_info.txt"

  : > "$PIDFILE"

  # 1) Non-destructive live kernel ring buffer stream (does not steal from logd)
  if [ -r /dev/kmsg ]; then
    spawn_detached "$dir/kmsg.log" cat /dev/kmsg
  elif command -v dmesg >/dev/null 2>&1; then
    spawn_detached "$dir/kmsg.log" dmesg -w
  fi

  # 2) Android crash + system + events buffers (built-in rotation, max ~12 MB)
  if command -v logcat >/dev/null 2>&1; then
    spawn_detached "" sh "$MODDIR/logger.sh" _logcat "$dir" "$dir/logcat_sys.log" 4096 3 -b main -b crash -b system -b events

    # 3) Radio buffer
    spawn_detached "" sh "$MODDIR/logger.sh" _logcat "$dir" "$dir/logcat_radio.log" 2048 2 -b radio
  fi

  # 4) Lightweight 60s health snapshot + rotation + sync loop
  spawn_detached "" sh "$MODDIR/logger.sh" _monitor "$dir"

  spawn_detached "" sh "$MODDIR/logger.sh" _watchdog "$dir"

  prune_sessions
  sleep 1
  pid_count=$(count_alive_pids)
  if [ "$pid_count" -gt 0 ]; then
    echo "Logger started ($pid_count PIDs, $dir)"
    return 0
  else
    rm -f "$PIDFILE" "$STATE"
    echo "Error: logger processes exited immediately" >&2
    return 1
  fi
}

status_logger() {
  sessions=0
  size_kb=0
  if [ -d "$LOGROOT" ]; then
    sessions=$(ls -1d "$LOGROOT"/session_* 2>/dev/null | wc -l | tr -d ' ')
    [ -n "$sessions" ] || sessions=0
    size_kb=$(du -sk "$LOGROOT" 2>/dev/null | awk '{print $1}')
    [ -n "$size_kb" ] || size_kb=0
  fi
  last_br=$(getprop ro.boot.bootreason)
  [ -n "$last_br" ] || last_br=$(getprop sys.boot.reason)
  [ -n "$last_br" ] || last_br=$(getprop vendor.boot.reason)
  [ -n "$last_br" ] || last_br=$(getprop sys.boot.reason.last)
  [ -n "$last_br" ] || last_br="n/a"
  pid_count=$(count_alive_pids)
  active=$(cat "$STATE" 2>/dev/null || echo none)
  kmsg_kb=0
  lcat_kb=0
  snap_kb=0
  if [ "$active" != "none" ] && [ -d "$active" ]; then
    kmsg_kb=$(du -sk "$active/kmsg.log" 2>/dev/null | awk '{print $1}'); [ -n "$kmsg_kb" ] || kmsg_kb=0
    lcat_kb=$(du -sk "$active/logcat_sys.log" 2>/dev/null | awk '{print $1}'); [ -n "$lcat_kb" ] || lcat_kb=0
    snap_kb=$(du -sk "$active/snapshot.log" 2>/dev/null | awk '{print $1}'); [ -n "$snap_kb" ] || snap_kb=0
  fi
  if [ "$pid_count" -gt 0 ]; then
    echo "running=1"
  else
    echo "running=0"
  fi
  echo "pids=$pid_count"
  echo "sessions=$sessions"
  echo "size_kb=$size_kb"
  echo "kmsg_kb=$kmsg_kb"
  echo "lcat_kb=$lcat_kb"
  echo "snap_kb=$snap_kb"
  echo "active=$active"
  echo "last_bootreason=$last_br"
}

export_logs() {
  mkdir -p "$EXPORT_DIR"
  ts=$(date '+%Y%m%d_%H%M%S')
  sync 2>/dev/null || true
  if [ ! -d "$LOGROOT" ] || [ -z "$(ls -A "$LOGROOT" 2>/dev/null)" ]; then
    echo "Error: no logs found to export"
    exit 1
  fi
  if command -v zip >/dev/null 2>&1; then
    out="$EXPORT_DIR/Orion-Logs-${ts}.zip"
    (cd "$LOGROOT" && zip -9 -r "$out" . >/dev/null 2>&1) || {
      echo "Error: zip failed"
      exit 1
    }
  else
    out="$EXPORT_DIR/Orion-Logs-${ts}.tar.gz"
    tar -czf "$out" -C "$LOGROOT" . 2>/dev/null || {
      echo "Error: tar export failed"
      exit 1
    }
  fi
  echo "Exported: $out"
}

clear_logs() {
  if is_running; then
    active=$(cat "$STATE" 2>/dev/null)
    for d in "$LOGROOT"/session_*; do
      [ -d "$d" ] || continue
      [ "$d" = "$active" ] && continue
      rm -rf "$d"
    done
    echo "Cleared old sessions (active session kept)"
  else
    rm -rf "$LOGROOT"/session_* "$BOOTLOG" "$LAST_BOOTID" "$STATE"
    echo "All logs cleared"
  fi
}

case "${1:-status}" in
  start) start_logger ;;
  stop) stop_logger ;;
  status) status_logger ;;
  export) export_logs ;;
  clear) clear_logs ;;
  _monitor) monitor_loop "$2" ;;
  _watchdog) watchdog_loop "$2" ;;
  _logcat) shift; logcat_runner "$@" ;;
  *) echo "Usage: sh $MODDIR/logger.sh [start|stop|status|export|clear]"; exit 1 ;;
esac
