#!/system/bin/sh
MODDIR=${0%/*}
FLAG=$MODDIR/bypass.flag
BYPASS=/sys/class/power_supply/battery/bypass_charging
USB=/sys/class/power_supply/usb/present
BAT=/sys/class/power_supply/battery

show_status() {
  cap=$(cat "$BAT/capacity" 2>/dev/null || echo "-")
  st=$(cat "$BAT/status" 2>/dev/null || echo "-")
  pres=$(cat "$USB/present" 2>/dev/null || echo "-")
  bp=$(cat "$BYPASS" 2>/dev/null || echo "missing")
  temp=$(awk -v t="$(cat "$BAT/temp" 2>/dev/null || echo 0)" 'BEGIN{printf "%.1f C", t/10}')
  mf=0
  [ -f "$FLAG" ] && mf=$(cat "$FLAG" 2>/dev/null || echo 0)
  echo "Battery       : ${cap}% (${st}, ${temp})"
  echo "Charger       : present=${pres}"
  echo "Bypass active : ${bp}"
  echo "Manual flag   : ${mf}"
}

case "${1:-status}" in
  on|1)
    [ -e "$BYPASS" ] || { echo "Error: $BYPASS not found"; exit 1; }
    [ "$(cat "$USB" 2>/dev/null)" = 1 ] || { echo "Error: connect a charger first"; exit 1; }
    if echo 1 > "$BYPASS" 2>/dev/null; then
      echo 1 > "$FLAG"
      echo "Bypass charging ON (auto-disables on unplug, <=15%, or >48 C)"
    else
      echo "Failed to enable bypass (kernel requires >15% SoC and <=48 C)"
      exit 1
    fi
    show_status
    ;;
  off|0)
    echo 0 > "$FLAG"
    if [ -e "$BYPASS" ]; then
      echo 0 > "$BYPASS" 2>/dev/null || true
    fi
    echo "Manual bypass charging OFF (80% limit still applies if enabled)"
    show_status
    ;;
  status|"")
    show_status
    ;;
  *)
    echo "Usage: sh $MODDIR/bypass.sh [on|off|status]"
    exit 1
    ;;
esac
