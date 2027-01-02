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
LCAT_SYS_MAX_BYTES=8388608 # 8 MB (+ logcat_sys.prev.log => max ~16 MB)
LCAT_RAD_MAX_BYTES=4194304 # 4 MB (+ logcat_radio.prev.log => max ~8 MB)
ERR_MAX_BYTES=262144       # 256 KB cap for collector error logs
SNAP_MAX_BYTES=2097152     # 2 MB (+ snapshot.prev.log => max ~4 MB)
SNAP_INTERVAL=60           # seconds
SYNC_EVERY_SNAPS=3         # global sync every 3 snapshots (3 min) instead of every 60s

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
  # Collect tracked PIDs, child PID files, and any orphan referencing $LOGROOT or runners
  targets=""
  if [ -f "$PIDFILE" ]; then
    while read -r p; do
      if pid_matches_logger "$p"; then
        targets="$targets $p"
      fi
    done < "$PIDFILE"
  fi
  active=$(cat "$STATE" 2>/dev/null || echo "")
  if [ -n "$active" ] && [ -d "$active" ]; then
    for cpf in "$active"/.pid_*; do
      [ -f "$cpf" ] || continue
      cpid=$(cat "$cpf" 2>/dev/null)
      if pid_matches_logger "$cpid"; then
        targets="$targets $cpid"
      fi
    done
  fi
  for pf in /proc/[0-9]*/cmdline; do
    p=${pf#/proc/}
    p=${p%/cmdline}
    [ "$p" = "$$" ] && continue
    [ -r "$pf" ] || continue
    cmd=$(tr '\0' ' ' < "$pf" 2>/dev/null)
    case "$cmd" in
      *"$LOGROOT/"*|*"logger.sh _monitor"*|*"logger.sh _logcat"*|*"logger.sh _kmsg"*|*"cat /dev/kmsg"*)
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
  if [ -n "$active" ] && [ -d "$active" ]; then
    rm -f "$active"/.pid_*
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
  dest="$LOGROOT/previous_boot_${ts}"
  found=0
  for f in /sys/fs/pstore/* /proc/last_kmsg; do
    [ -f "$f" ] || continue
    [ "$found" = 1 ] || mkdir -p "$dest"
    found=1
    cp -f "$f" "$dest/${f##*/}" 2>/dev/null || true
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

# Rotate a log file in-place so active O_APPEND writers stay valid after truncation.
rotate_in_place() {
  _f=$1
  _prev=$2
  _max=$3
  [ -f "$_f" ] || return 0
  _sz=$(wc -c < "$_f" 2>/dev/null | tr -d ' ')
  if [ "${_sz:-0}" -gt "$_max" ]; then
    cp -f "$_f" "$_prev" 2>/dev/null || true
    : > "$_f"
  fi
}

trim_err_log() {
  _ef=$1
  [ -f "$_ef" ] || return 0
  _sz=$(wc -c < "$_ef" 2>/dev/null | tr -d ' ')
  if [ "${_sz:-0}" -gt "$ERR_MAX_BYTES" ]; then
    tail -n 50 "$_ef" > "${_ef}.tmp" 2>/dev/null && mv -f "${_ef}.tmp" "$_ef" 2>/dev/null || : > "$_ef"
  fi
}

write_snapshot() {
  dir=$1
  do_sync=${2:-0}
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

  rotate_in_place "$dir/kmsg.log" "$dir/kmsg.prev.log" "$KMSG_MAX_BYTES"
  rotate_in_place "$dir/logcat_sys.log" "$dir/logcat_sys.prev.log" "$LCAT_SYS_MAX_BYTES"
  rotate_in_place "$dir/logcat_radio.log" "$dir/logcat_radio.prev.log" "$LCAT_RAD_MAX_BYTES"
  rotate_in_place "$snap" "$dir/snapshot.prev.log" "$SNAP_MAX_BYTES"
  trim_err_log "$dir/logcat_err.log"
  trim_err_log "$dir/kmsg_err.log"

  # Commit recent pre-crash logs to flash periodically without waking storage every minute
  if [ "$do_sync" = 1 ]; then
    sync 2>/dev/null || true
  fi
}

monitor_loop() {
  dir=$1
  [ -d "$dir" ] || exit 1
  trap "" HUP
  child=""
  trap 'if [ -n "$child" ]; then kill "$child" 2>/dev/null || true; fi; exit 0' TERM INT
  tick=0
  while [ -d "$dir" ]; do
    do_sync=0
    tick=$((tick + 1))
    if [ "$tick" -ge "$SYNC_EVERY_SNAPS" ]; then
      do_sync=1
      tick=0
    fi
    write_snapshot "$dir" "$do_sync"
    sleep "$SNAP_INTERVAL" &
    child=$!
    wait "$child" 2>/dev/null || true
    child=""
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

next_backoff() {
  case "${1:-5}" in
    5) echo 15 ;;
    15) echo 60 ;;
    *) echo 300 ;;
  esac
}

kmsg_runner() {
  dir=$1
  trap "" HUP
  child=""
  pidf="$dir/.pid_kmsg"
  trap 'if [ -n "$child" ]; then kill "$child" 2>/dev/null || true; fi; rm -f "$pidf"; exit 0' TERM INT
  fails=0
  backoff=5
  err="$dir/kmsg_err.log"
  while [ -d "$dir" ]; do
    trim_err_log "$err"
    t0=$(date +%s 2>/dev/null || echo 0)
    if [ -r /dev/kmsg ]; then
      cat /dev/kmsg </dev/null >> "$dir/kmsg.log" 2>>"$err" &
    elif command -v dmesg >/dev/null 2>&1; then
      dmesg -w </dev/null >> "$dir/kmsg.log" 2>>"$err" &
    else
      echo "[$(date '+%Y-%m-%d %H:%M:%S')] no readable kernel log source" >> "$err"
      rm -f "$pidf"
      return 1
    fi
    child=$!
    echo "$child" > "$pidf"
    wait "$child" 2>/dev/null
    rc=$?
    child=""
    rm -f "$pidf"
    t1=$(date +%s 2>/dev/null || echo 0)
    if [ $((t1 - t0)) -ge 60 ]; then
      fails=0
      backoff=5
    else
      fails=$((fails + 1))
      backoff=$(next_backoff "$backoff")
    fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] kernel collector exited rc=$rc (fail #$fails); retry in ${backoff}s" >> "$err"
    sleep "$backoff" &
    child=$!
    wait "$child" 2>/dev/null || true
    child=""
  done
}

logcat_runner() {
  dir=$1
  out=$2
  rot_kb=$3
  rot_cnt=$4
  shift 4
  trap "" HUP
  child=""
  pidf="$dir/.pid_${out##*/}"
  trap 'if [ -n "$child" ]; then kill "$child" 2>/dev/null || true; fi; rm -f "$pidf"; exit 0' TERM INT
  i=0
  while [ "$i" -lt 20 ]; do
    [ "$(getprop init.svc.logd 2>/dev/null)" = "running" ] && break
    sleep 1 &
    child=$!
    wait "$child" 2>/dev/null || true
    child=""
    i=$((i + 1))
  done
  err="$dir/logcat_err.log"
  fails=0
  backoff=5
  while [ -d "$dir" ]; do
    trim_err_log "$err"
    t0=$(date +%s 2>/dev/null || echo 0)
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] starting logcat ($*) -> $out (logd=$(getprop init.svc.logd 2>/dev/null))" >> "$err"
    # Stream stdout via O_APPEND instead of -f/-r so Android 14 logcat skips
    # pinLogFile()/fallocate()/fdopen("w"), which caused fwrite EIO on F2FS.
    # AOSP logcat calls fflush(stdout) on every line in blocking mode.
    logcat -v threadtime "$@" </dev/null >>"$out" 2>>"$err" &
    child=$!
    echo "$child" > "$pidf"
    wait "$child" 2>/dev/null
    rc=$?
    child=""
    rm -f "$pidf"
    t1=$(date +%s 2>/dev/null || echo 0)
    if [ $((t1 - t0)) -ge 60 ]; then
      fails=0
      backoff=5
    else
      fails=$((fails + 1))
      backoff=$(next_backoff "$backoff")
    fi
    if [ "$fails" -ge 6 ]; then
      echo "[$(date '+%Y-%m-%d %H:%M:%S')] logcat exited rc=$rc (persistent fail #$fails); pausing ${backoff}s to save battery" >> "$err"
    else
      echo "[$(date '+%Y-%m-%d %H:%M:%S')] logcat exited rc=$rc (fail #$fails); retry in ${backoff}s" >> "$err"
    fi
    sleep "$backoff" &
    child=$!
    wait "$child" 2>/dev/null || true
    child=""
  done
}

start_logger() {
  ensure_logroot
  record_boot_info
  if is_running; then
    pid_count=$(count_alive_pids)
    echo "Logger already running ($pid_count PIDs, self-restarting collectors, $(cat "$STATE" 2>/dev/null))"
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
    spawn_detached "" sh "$MODDIR/logger.sh" _kmsg "$dir"
  elif command -v dmesg >/dev/null 2>&1; then
    spawn_detached "" sh "$MODDIR/logger.sh" _kmsg "$dir"
  fi

  # 2) Android crash + system + events buffers (built-in rotation, max ~12 MB)
  if command -v logcat >/dev/null 2>&1; then
    spawn_detached "" sh "$MODDIR/logger.sh" _logcat "$dir" "$dir/logcat_sys.log" 4096 3 -b main -b crash -b system -b events

    # 3) Radio buffer
    spawn_detached "" sh "$MODDIR/logger.sh" _logcat "$dir" "$dir/logcat_radio.log" 2048 2 -b radio
  fi

  # 4) Lightweight 60s health snapshot + rotation + sync loop
  spawn_detached "" sh "$MODDIR/logger.sh" _monitor "$dir"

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
  radio_kb=0
  snap_kb=0
  if [ "$active" != "none" ] && [ -d "$active" ]; then
    kmsg_kb=$(du -sk "$active/kmsg.log" 2>/dev/null | awk '{print $1}'); [ -n "$kmsg_kb" ] || kmsg_kb=0
    lcat_kb=$(du -sk "$active/logcat_sys.log" 2>/dev/null | awk '{print $1}'); [ -n "$lcat_kb" ] || lcat_kb=0
    radio_kb=$(du -sk "$active/logcat_radio.log" 2>/dev/null | awk '{print $1}'); [ -n "$radio_kb" ] || radio_kb=0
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
  echo "radio_kb=$radio_kb"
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
  _kmsg) kmsg_runner "$2" ;;
  _watchdog) echo "watchdog removed; collectors self-restart" ;;
  _logcat) shift; logcat_runner "$@" ;;
  *) echo "Usage: sh $MODDIR/logger.sh [start|stop|status|export|clear]"; exit 1 ;;
esac
