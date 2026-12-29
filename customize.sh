# Preserve user config across module updates
old=/data/adb/modules/munch618_tweaks/config.sh
if [ -f "$old" ]; then
  cp "$old" "$MODPATH/config.sh"
  ui_print "- Preserved existing config.sh"
fi

case "$(uname -r)" in
  6.18.*) ui_print "- Detected Linux $(uname -r)" ;;
  *) ui_print "! Non-6.18 uname ($(uname -r)) — fine if using SuSFS uname spoof" ;;
esac

if [ -e /sys/class/power_supply/battery/bypass_charging ]; then
  ui_print "- True kernel bypass_charging node found"
else
  ui_print "! bypass_charging node missing; 80% limit will fall back to input_suspend"
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/bypass.sh" 0 0 0755

ui_print "- Defaults: only Bootloader spoof (HIDE_BL=1) is ON; all other tweaks start OFF"
ui_print "- Tap Action button in manager anytime for live status"
ui_print "- Safe mode: press Volume Down repeatedly during boot if needed"
