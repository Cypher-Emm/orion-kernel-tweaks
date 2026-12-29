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
  [ -n "$DEFAULT_QDISC" ]   && w "$DEFAULT_QDISC"   "$N/core/default_qdisc"
  [ -n "$TCP_CC" ]          && w "$TCP_CC"          "$N/ipv4/tcp_congestion_control"
  [ -n "$TCP_FASTOPEN" ]    && w "$TCP_FASTOPEN"    "$N/ipv4/tcp_fastopen"
  [ -n "$NETDEV_BACKLOG" ]  && w "$NETDEV_BACKLOG"  "$N/core/netdev_max_backlog"
  [ -n "$SOMAXCONN" ]       && w "$SOMAXCONN"       "$N/core/somaxconn"
  [ -n "$SYN_BACKLOG" ]     && w "$SYN_BACKLOG"     "$N/ipv4/tcp_max_syn_backlog"
  [ -n "$FIN_TIMEOUT" ]     && w "$FIN_TIMEOUT"     "$N/ipv4/tcp_fin_timeout"
fi

if [ "$VM" = 1 ]; then
  V=/proc/sys/vm
  [ -n "$SWAPPINESS" ]    && w "$SWAPPINESS" "$V/swappiness"
  [ -n "$MGLRU_MIN_TTL" ] && w "$MGLRU_MIN_TTL" /sys/kernel/mm/lru_gen/min_ttl_ms
fi

zram_setup() {
  z=/sys/block/zram0
  dev=/dev/block/zram0
  [ -e "$z" ] || { log "zram: not present"; return; }
  if [ -n "$ZRAM_PERCENT" ] && [ "$ZRAM_PERCENT" != 0 ]; then
    size=$(awk -v p="$ZRAM_PERCENT" '/MemTotal/{printf "%.0f", $2*1024*p/100}' /proc/meminfo)
  else
    size=$(cat "$z/disksize" 2>/dev/null)
  fi
  [ -n "$size" ] && [ "$size" != 0 ] || { log "zram: unknown size, keeping default"; return; }
  back=$(cat "$z/backing_dev" 2>/dev/null)
  swapoff "$dev" 2>/dev/null
  if grep -q zram0 /proc/swaps; then
    log "zram: swapoff failed, keeping ROM default"
    return
  fi
  w 1 "$z/reset"
  [ -n "$ZRAM_ALGO" ] && w "$ZRAM_ALGO" "$z/comp_algorithm"
  [ -n "$back" ] && [ "$back" != none ] && w "$back" "$z/backing_dev"
  w "$size" "$z/disksize"
  mkswap "$dev" >/dev/null 2>&1
  swapon -p 32758 "$dev" 2>/dev/null || swapon "$dev" 2>/dev/null
  if grep -q zram0 /proc/swaps; then
    log "zram: active ($ZRAM_ALGO, ${size} bytes)"
  else
    log "zram: FAIL swapon"
  fi
}
[ "$ZRAM" = 1 ] && [ "$APPLY_NOW" = 0 ] && zram_setup

if [ "$IO" = 1 ]; then
  if [ -n "$READ_AHEAD" ]; then
    for q in /sys/block/sd*/queue /sys/block/dm-*/queue; do
      [ -e "$q" ] || continue
      w "$READ_AHEAD" "$q/read_ahead_kb"
    done
  fi
  if [ -n "$IO_SCHED" ]; then
    for q in /sys/block/sd*/queue; do
      [ -e "$q" ] || continue
      w "$IO_SCHED" "$q/scheduler"
    done
  fi
  if [ -n "$F2FS_CP_INTERVAL" ]; then
    for f in /sys/fs/f2fs/*; do
      [ -e "$f" ] || continue
      w "$F2FS_CP_INTERVAL" "$f/cp_interval"
    done
  fi
fi

if [ "$CPU" = 1 ]; then
  if [ -n "$RATE_LIMIT_US" ]; then
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
      w "$RATE_LIMIT_US" "$p/schedutil/rate_limit_us"
    done
  fi
  if [ -n "$BG_UCLAMP_MAX" ]; then
    [ "$BG_UCLAMP_MAX" = 100 ] && w max /dev/cpuctl/background/cpu.uclamp.max || w "$BG_UCLAMP_MAX" /dev/cpuctl/background/cpu.uclamp.max
  fi
  if [ -n "$SYSBG_UCLAMP_MAX" ]; then
    [ "$SYSBG_UCLAMP_MAX" = 100 ] && w max /dev/cpuctl/system-background/cpu.uclamp.max || w "$SYSBG_UCLAMP_MAX" /dev/cpuctl/system-background/cpu.uclamp.max
  fi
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
    lout=$(sh "$MODDIR/logger.sh" start 2>&1) || true
    log "logger: ${lout:-start failed}"
  else
    lout=$(sh "$MODDIR/logger.sh" stop 2>&1) || true
    log "logger: ${lout:-stop failed}"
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
if [ "$LOGGER" = 1 ]; then
  lout=$(sh "$MODDIR/logger.sh" start 2>&1) || true
  log "logger: ${lout:-start failed}"
fi
log "startup complete (charge_daemon=$need_charge, touchboost=$TOUCHBOOST, logger=$LOGGER)"
