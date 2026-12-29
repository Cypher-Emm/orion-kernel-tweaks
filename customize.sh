# Preserve user config across module updates
old=/data/adb/modules/orion_kernel_tweaks/config.sh
if [ -f "$old" ]; then
  cp "$old" "$MODPATH/config.sh"
  ui_print "- Preserved existing config.sh"
fi

case "$(uname -r)" in
  6.18.*Orion*) ui_print "- Detected Orion Kernel ($(uname -r))" ;;
  6.18.*) ui_print "- Detected Linux $(uname -r)" ;;
  *) ui_print "! Non-6.18 uname ($(uname -r)) — fine if using SuSFS uname spoof" ;;
esac

if [ -e /sys/class/power_supply/battery/bypass_charging ]; then
  ui_print "- True kernel bypass_charging node found"
else
  ui_print "! bypass_charging node missing; charge limit will fall back to input_suspend"
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/bypass.sh" 0 0 0755
set_perm "$MODPATH/logger.sh" 0 0 0755

ui_print "- Defaults: Bootloader spoof & Fast Modem Recovery ON; all other tweaks OFF"
ui_print "- Open the WebUI button on the module card to view live values & control settings"
ui_print "- Safe mode: press Volume Down repeatedly during boot if needed"
