#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/config.sh"
[ "$HIDE_BL" = 1 ] || exit 0

RP=$(command -v resetprop 2>/dev/null)
[ -n "$RP" ] || [ ! -x /data/adb/ksu/bin/resetprop ] || RP=/data/adb/ksu/bin/resetprop
[ -n "$RP" ] || [ ! -x /data/adb/ksud ] || RP="/data/adb/ksud resetprop"
[ -n "$RP" ] || exit 0

# Spoof bootloader-related properties to locked/green. Bootloader remains unlocked.
rp() { $RP -n "$1" "$2" 2>/dev/null; }
rp ro.boot.verifiedbootstate green
rp ro.boot.flash.locked 1
rp ro.boot.vbmeta.device_state locked
rp ro.boot.veritymode enforcing
rp ro.boot.warranty_bit 0
rp ro.warranty_bit 0
rp vendor.boot.verifiedbootstate green
rp vendor.boot.vbmeta.device_state locked
rp ro.secureboot.lockstate locked
rp ro.oem_unlock_supported 0
