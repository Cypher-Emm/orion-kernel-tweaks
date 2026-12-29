#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/config.sh"
LOG=/data/adb/orion_kernel_tweaks.log
FLAG=$MODDIR/bypass.flag
PIDFILE=/data/adb/orion_charge.pid

log() { echo "$(date '+%H:%M:%S') $*" >> "$LOG"; }
w() {
  [ -e "$2" ] || return 0
  if echo "$1" > "$2" 2>/dev/null; then
    log "ok   $2 = $1"
  else
    log "FAIL $2 = $1"
  fi
}

RP=$(command -v resetprop 2>/dev/null)
[ -n "$RP" ] || [ ! -x /data/adb/ksu/bin/resetprop ] || RP=/data/adb/ksu/bin/resetprop
[ -n "$RP" ] || [ ! -x /data/adb/ksud ] || RP="/data/adb/ksud resetprop"

APPLY_NOW=0
[ "${1:-}" = "--apply-now" ] && APPLY_NOW=1

if [ "$APPLY_NOW" = 0 ]; then
  until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 5; done
  sleep 20   # let ROM init finish so values aren't overwritten
  : > "$LOG"
  log "starting Orion Kernel Tweaks (kernel $(uname -r))"
else
  log "applying live settings from WebUI"
fi

if [ "$HIDE_BL" = 1 ] && [ -n "$RP" ]; then
  $RP -n sys.oem_unlock_allowed 0 2>/dev/null
  log "ok   sys.oem_unlock_allowed = 0"
fi

if [ "$DISABLE_MODEM_RAMDUMP" = 1 ]; then
  setprop persist.vendor.ssr.enable_ramdumps 0 2>/dev/null
  /system/bin/stop vendor.ss_ramdump 2>/dev/null || true
  w 0 /sys/module/subsystem_restart/parameters/enable_ramdumps
  log "ok   modem ramdump disabled (persist.vendor.ssr.enable_ramdumps=0)"
fi

if [ "$NET" = 1 ]; then
  N=/proc/sys/net
  w "$DEFAULT_QDISC"   "$N/core/default_qdisc"
  w "$TCP_CC"          "$N/ipv4/tcp_congestion_control"
  w "$TCP_FASTOPEN"    "$N/ipv4/tcp_fastopen"
  w "$NETDEV_BACKLOG"  "$N/core/netdev_max_backlog"
  w "$SOMAXCONN"       "$N/core/somaxconn"
  w "$SYN_BACKLOG"     "$N/ipv4/tcp_max_syn_backlog"
  w "$FIN_TIMEOUT"     "$N/ipv4/tcp_fin_timeout"
  w 1                  "$N/ipv4/tcp_mtu_probing"
  w 1                  "$N/ipv4/tcp_no_metrics_save"
  w 0                  "$N/ipv4/tcp_slow_start_after_idle"
fi

if [ "$VM" = 1 ]; then
  V=/proc/sys/vm
  w "$SWAPPINESS" "$V/swappiness"
  w 0   "$V/page-cluster"
  w 80  "$V/vfs_cache_pressure"
  w 20  "$V/dirty_ratio"
  w 5   "$V/dirty_background_ratio"
  w 10  "$V/stat_interval"
  w 0   "$V/compaction_proactiveness"
  w 0   "$V/watermark_boost_factor"
  w y   /sys/kernel/mm/lru_gen/enabled
  w "$MGLRU_MIN_TTL" /sys/kernel/mm/lru_gen/min_ttl_ms
fi

zram_setup() {
  z=/sys/block/zram0
  dev=/dev/block/zram0
  [ -e "$z" ] || { log "zram: not present"; return; }
  size=$(awk -v p="$ZRAM_PERCENT" '/MemTotal/{printf "%.0f", $2*1024*p/100}' /proc/meminfo)
  back=$(cat "$z/backing_dev" 2>/dev/null)
  swapoff "$dev" 2>/dev/null
  if grep -q zram0 /proc/swaps; then
    log "zram: swapoff failed, keeping ROM default"
    return
  fi
  w 1 "$z/reset"
  w "$ZRAM_ALGO" "$z/comp_algorithm"
  [ -n "$back" ] && [ "$back" != none ] && w "$back" "$z/backing_dev"
  w "$size" "$z/disksize"
  mkswap "$dev" >/dev/null 2>&1
  swapon -p 32758 "$dev" 2>/dev/null || swapon "$dev" 2>/dev/null
  if grep -q zram0 /proc/swaps; then
    log "zram: active ($ZRAM_ALGO, ${ZRAM_PERCENT}%)"
  else
    log "zram: FAIL swapon"
  fi
  w 0 "$z/queue/read_ahead_kb"
}
[ "$ZRAM" = 1 ] && [ "$APPLY_NOW" = 0 ] && zram_setup

if [ "$IO" = 1 ]; then
  for q in /sys/block/sd*/queue /sys/block/dm-*/queue; do
    [ -e "$q" ] || continue
    w 0 "$q/iostats"
    w 0 "$q/add_random"
    w "$READ_AHEAD" "$q/read_ahead_kb"
  done
  for q in /sys/block/sd*/queue; do
    [ -e "$q" ] || continue
    w "$IO_SCHED" "$q/scheduler"
  done
  for f in /sys/fs/f2fs/*; do
    [ -e "$f" ] || continue
    w 0 "$f/iostat_enable"
    [ -n "$F2FS_CP_INTERVAL" ] && w "$F2FS_CP_INTERVAL" "$f/cp_interval"
  done
fi

if [ "$CPU" = 1 ]; then
  for p in /sys/devices/system/cpu/cpufreq/policy*; do
    w "$RATE_LIMIT_US" "$p/schedutil/rate_limit_us"
  done
  w "$BG_UCLAMP_MAX"    /dev/cpuctl/background/cpu.uclamp.max
  w "$SYSBG_UCLAMP_MAX" /dev/cpuctl/system-background/cpu.uclamp.max
fi

if [ "$DEBUG_OFF" = 1 ]; then
  w 0 /proc/sys/kernel/sched_schedstats
  w 0 /proc/sys/debug/exception-trace
fi

# ---- Optional daemons (only started when enabled — 0 CPU when off) ----
find_touch() {
  for e in /sys/class/input/event*; do
    case "$(cat "$e/device/name" 2>/dev/null)" in
      fts*|FTS*|*focaltech*) echo "/dev/input/${e##*/}"; return ;;
    esac
  done
}

touch_boost() {
  n=/dev/cpuctl/top-app/cpu.uclamp.min
  d=$(find_touch)
  if [ -z "$d" ] || [ ! -e "$n" ]; then
    log "touchboost: unavailable"
    return
  fi
  log "touchboost: $d"
  while true; do
    /system/bin/getevent -qc 1 "$d" >/dev/null 2>&1 || { sleep 10; continue; }
    old=$(cat "$n")
    if [ "$old" != max ] && [ "${old%.*}" -lt "$BOOST_UCLAMP" ]; then
      echo "$BOOST_UCLAMP" > "$n"
      sleep "$BOOST_SECONDS"
      cur=$(cat "$n")
      [ "${cur%.*}" = "$BOOST_UCLAMP" ] && echo "$old" > "$n"
    else
      sleep "$BOOST_SECONDS"
    fi
  done
}

# True bypass charging + charge limit daemon.
charge_daemon() {
  b=/sys/class/power_supply/battery
  u=/sys/class/power_supply/usb
  if [ -e "$b/bypass_charging" ]; then
    n="$b/bypass_charging"
    mode="bypass_charging"
  elif [ -e "$b/input_suspend" ]; then
    n="$b/input_suspend"
    mode="input_suspend"
  elif [ -e "$b/battery_input_suspend" ]; then
    n="$b/battery_input_suspend"
    mode="input_suspend"
  else
    log "charge: no supported charging control node found"
    return
  fi

  once=0
  [ "${1:-}" = "once" ] && once=1
  if [ "$once" = 0 ]; then
    log "charge: using $mode ($n), limit=$CHARGE_LIMIT (${CUT_AT}%/${RESUME_AT}%), manual_default=$BYPASS_MANUAL"
  fi
  last_present=

  while true; do
    [ -f "$MODDIR/config.sh" ] && . "$MODDIR/config.sh"
    present=$(cat "$u/present" 2>/dev/null || echo 0)
    cap=$(cat "$b/capacity" 2>/dev/null)
    manual=$BYPASS_MANUAL
    [ -f "$FLAG" ] && manual=$(cat "$FLAG" 2>/dev/null || echo "$BYPASS_MANUAL")

    if [ "$present" != 1 ]; then
      if [ "$last_present" = 1 ] && [ -f "$FLAG" ]; then
        rm -f "$FLAG"
        log "charge: unplugged, cleared manual bypass flag"
      fi
      last_present=0
      [ "$once" = 1 ] && return 0
      # Exit cleanly if nothing needs monitoring (zero idle CPU)
      if [ "$CHARGE_LIMIT" != 1 ] && [ "$BYPASS_MANUAL" != 1 ] && [ ! -f "$FLAG" ]; then
        rm -f "$PIDFILE"
        log "charge: disabled, exiting daemon"
        return 0
      fi
      sleep 60
      continue
    fi

    last_present=1
    want=
    if [ "$manual" = 1 ]; then
      want=1
    elif [ "$CHARGE_LIMIT" = 1 ] && [ -n "$cap" ]; then
      if [ "$cap" -ge "$CUT_AT" ]; then
        want=1
      elif [ "$cap" -le "$RESUME_AT" ]; then
        want=0
      fi
    else
      want=0
    fi

    if [ -n "$want" ]; then
      cur=$(cat "$n" 2>/dev/null || echo 0)
      if [ "$cur" != "$want" ]; then
        if echo "$want" > "$n" 2>/dev/null; then
          log "charge: ${cap}% ${mode}=${want} (manual=${manual})"
        else
          log "charge: FAIL writing ${mode}=${want} at ${cap}% (check temp <=48C & SoC >15%)"
        fi
      fi
    fi
    [ "$once" = 1 ] && return 0
    sleep 30
  done
}

charge_running() {
  [ -f "$PIDFILE" ] || return 1
  oldpid=$(cat "$PIDFILE" 2>/dev/null)
  [ -n "$oldpid" ] && kill -0 "$oldpid" 2>/dev/null
}

need_charge=0
if [ "$CHARGE_LIMIT" = 1 ] || [ "$BYPASS_MANUAL" = 1 ] || [ -f "$FLAG" ]; then
  need_charge=1
fi

if [ "$APPLY_NOW" = 1 ]; then
  if [ "$need_charge" = 1 ]; then
    charge_daemon once
    if ! charge_running; then
      charge_daemon &
      echo $! > "$PIDFILE"
    fi
  else
    if charge_running; then
      kill "$(cat "$PIDFILE")" 2>/dev/null || true
      rm -f "$PIDFILE"
      log "charge: stopped daemon (disabled)"
    fi
    charge_daemon once
  fi
  if [ "$LOGGER" = 1 ]; then
    sh "$MODDIR/logger.sh" start >/dev/null 2>&1 || true
    log "logger: started"
  else
    sh "$MODDIR/logger.sh" stop >/dev/null 2>&1 || true
    log "logger: stopped"
  fi
  log "live apply finished"
  exit 0
fi

[ "$TOUCHBOOST" = 1 ] && touch_boost &
if [ "$need_charge" = 1 ]; then
  charge_daemon &
  echo $! > "$PIDFILE"
else
  rm -f "$PIDFILE"
fi
[ "$LOGGER" = 1 ] && sh "$MODDIR/logger.sh" start >/dev/null 2>&1
log "startup complete (charge_daemon=$need_charge, touchboost=$TOUCHBOOST, logger=$LOGGER)"
