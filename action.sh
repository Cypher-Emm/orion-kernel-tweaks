#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/config.sh"
b=/sys/class/power_supply/battery
u=/sys/class/power_supply/usb
r() { cat "$1" 2>/dev/null || echo -; }

echo "== Munch 6.18 Tweaks Status =="
echo "Kernel  : $(uname -r)"
echo "Battery : $(r $b/capacity)% $(r $b/status), $(awk -v t="$(r $b/temp)" 'BEGIN{printf "%.1f C", t/10}')"
echo "Power   : $(awk -v v="$(r $b/voltage_now)" -v i="$(r $b/current_now)" 'BEGIN{if(i<0)i=-i; printf "%.1f W", v*i/1e12}')"
echo "Charger : present=$(r $u/present) fastcharge_mode=$(r $u/fastcharge_mode) pd_auth=$(r $u/pd_authentication) power_max=$(r $u/power_max)"
echo "Bypass  : kernel=$(r $b/bypass_charging) input_suspend=$(r $b/input_suspend) limit=${CHARGE_LIMIT} (${CUT_AT}%/${RESUME_AT}%)"
if [ -f "$MODDIR/bypass.flag" ]; then
  echo "Manual  : bypass.flag=$(cat "$MODDIR/bypass.flag")"
else
  echo "Manual  : bypass.flag=unset (default ${BYPASS_MANUAL})"
fi

echo "== Network =="
echo "cc=$(r /proc/sys/net/ipv4/tcp_congestion_control) qdisc=$(r /proc/sys/net/core/default_qdisc) fastopen=$(r /proc/sys/net/ipv4/tcp_fastopen)"

echo "== Memory / ZRAM =="
echo "swappiness=$(r /proc/sys/vm/swappiness) mglru=$(r /sys/kernel/mm/lru_gen/enabled) min_ttl_ms=$(r /sys/kernel/mm/lru_gen/min_ttl_ms)"
echo "zram algo: $(r /sys/block/zram0/comp_algorithm)"
cat /proc/swaps 2>/dev/null

echo "== I/O =="
echo "sda scheduler: $(r /sys/block/sda/queue/scheduler) read_ahead=$(r /sys/block/sda/queue/read_ahead_kb)"

echo "== Bootloader Spoof =="
for p in ro.boot.verifiedbootstate ro.boot.flash.locked ro.boot.vbmeta.device_state ro.boot.veritymode; do
  echo "$p=$(getprop "$p")"
done

echo "== Recent Log =="
grep -E "FAIL|zram|charge:|touchboost|starting" /data/adb/munch618_tweaks.log 2>/dev/null | tail -n 20
echo ""
echo "Tip: toggle bypass in Termux with:"
echo "  su -c 'sh $MODDIR/bypass.sh on|off|status'"
