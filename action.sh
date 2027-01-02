#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/config.sh"
b=/sys/class/power_supply/battery
u=/sys/class/power_supply/usb
rd() { cat "$1" 2>/dev/null || echo -; }

echo "== Orion Kernel Tweaks Status =="
echo "Kernel  : $(uname -r)"
echo "Battery : $(rd $b/capacity)% $(rd $b/status), $(awk -v t="$(rd $b/temp)" 'BEGIN{printf "%.1f C", t/10}')"
echo "Power   : $(awk -v v="$(rd $b/voltage_now)" -v i="$(rd $b/current_now)" 'BEGIN{if(i<0)i=-i; printf "%.1f W", v*i/1e12}')"
echo "Charger : present=$(rd $u/present) fastcharge_mode=$(rd $u/fastcharge_mode) pd_auth=$(rd $u/pd_authentication) power_max=$(rd $u/power_max)"
echo "Bypass  : kernel=$(rd $b/bypass_charging) input_suspend=$(rd $b/input_suspend) limit=${CHARGE_LIMIT} (${CUT_AT}%/${RESUME_AT}%)"
if [ -f "$MODDIR/bypass.flag" ]; then
  echo "Manual  : bypass.flag=$(cat "$MODDIR/bypass.flag")"
else
  echo "Manual  : bypass.flag=unset (default ${BYPASS_MANUAL})"
fi

echo "== Modem SSR / Ramdump =="
echo "enable_ramdumps=$(getprop persist.vendor.ssr.enable_ramdumps) ss_ramdump=$(getprop init.svc.vendor.ss_ramdump) restart_level=$(getprop persist.vendor.ssr.restart_level)"

echo "== Crash Logger =="
sh "$MODDIR/logger.sh" status 2>/dev/null || echo "unavailable"

echo "== Network =="
echo "cc=$(rd /proc/sys/net/ipv4/tcp_congestion_control) qdisc=$(rd /proc/sys/net/core/default_qdisc) fastopen=$(rd /proc/sys/net/ipv4/tcp_fastopen)"

echo "== Memory / ZRAM =="
echo "swappiness=$(rd /proc/sys/vm/swappiness) page-cluster=$(rd /proc/sys/vm/page-cluster) wmark_scale=$(rd /proc/sys/vm/watermark_scale_factor) mglru=$(rd /sys/kernel/mm/lru_gen/enabled)"
echo "zram algo: $(rd /sys/block/zram0/comp_algorithm)"
cat /proc/swaps 2>/dev/null

echo "== I/O =="
echo "sda scheduler: $(rd /sys/block/sda/queue/scheduler) read_ahead=$(rd /sys/block/sda/queue/read_ahead_kb)"

echo "== CPU =="
echo "schedutil up/down=$(rd /sys/devices/system/cpu/cpufreq/policy0/schedutil/up_rate_limit_us)/$(rd /sys/devices/system/cpu/cpufreq/policy0/schedutil/down_rate_limit_us) us bg=$(rd /dev/cpuctl/background/cpu.uclamp.max) sysbg=$(rd /dev/cpuctl/system-background/cpu.uclamp.max)"

echo "== Bootloader Spoof =="
for p in ro.boot.verifiedbootstate ro.boot.flash.locked ro.boot.vbmeta.device_state ro.boot.veritymode; do
  echo "$p=$(getprop "$p")"
done

echo "== Recent Log =="
grep -E "FAIL|zram|charge:|touchboost|starting|startup|modem|logger:|live apply" /data/adb/orion_kernel_tweaks.log 2>/dev/null | tail -n 20
echo ""
echo "Tip: open the WebUI button on the module card, or toggle bypass in Termux:"
echo "  su -c 'sh $MODDIR/bypass.sh on|off|status'"
