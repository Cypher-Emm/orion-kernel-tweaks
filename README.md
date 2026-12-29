# Munch 6.18 Tweaks

Custom KernelSU / BakaSU tweaks module with a built-in **offline WebUI**, tailored for the POCO F4 (`munch`) **Linux 6.18 SuSFS** kernel (`final-tests` branch of [`Cypher-Emm/kernel_munch-6.18`](https://github.com/Cypher-Emm/kernel_munch-6.18)).

## Features (Default Settings)

- **Built-in WebUI (`webroot/`)**: Control everything straight from the **WebUI / Open** button on the module card in BakaSU / KernelSU — 100% offline, no Termux commands needed.
  - **Overview:** Live battery/power/temp/bypass/bootloader status cards, instant Bypass Charging ON/OFF toggle, 80% charge limit sliders, always-bypass toggle, and bootloader spoof toggle.
  - **Tuning:** Network (`bbr`/`fq`/Fast Open/buffers), Memory & MGLRU, ZRAM, Storage I/O, CPU `schedutil` & `uclamp`, debug overhead, optional touch boost daemon, and Reset Defaults.
  - **Status & Log:** Live active kernel values, `/proc/swaps` table, and module log viewer with Clear button.
  - **Save & Apply Live:** Writes `config.sh` atomically and applies live kernel tunables immediately (`ZRAM` size/algo, `HIDE_BL` boot props, and `TOUCHBOOST` take effect after reboot).
- **Bootloader Locked Spoof (`HIDE_BL=1`)**: Spoofs verified boot / bootloader lock properties to `green` / `locked` / `enforcing` via `resetprop -n` at `post-fs-data`, plus `sys.oem_unlock_allowed=0`. (Does not actually relock the bootloader.)
- **80% Charging Limit (`CHARGE_LIMIT=1`)**: Enables **true kernel bypass charging** (`/sys/class/power_supply/battery/bypass_charging`) at **80%** and resumes charging at **75%**. Falls back to `input_suspend` / `battery_input_suspend` if used on a kernel without `bypass_charging`.
- **Live Bypass Charging Toggle (`bypass.sh`)**: Toggle bypass charging from the WebUI or Termux. Auto-clears the manual flag when you unplug the charger. Kernel enforces safety cutoffs (`>15%` battery, `<=48°C`, charger connected).
- **Network (`NET=1`)**: `bbr` TCP congestion control + `fq` qdisc, fast open, and tuned backlogs.
- **Memory & ZRAM (`VM=1`, `ZRAM=1`)**: MGLRU (`min_ttl_ms=1000`), `swappiness=100`, `lz4` ZRAM at 50% RAM (skips safely if `swapoff` fails).
- **I/O (`IO=1`)**: `mq-deadline` scheduler, `read_ahead_kb=256`, `iostats=0`, `add_random=0`, F2FS `iostat_enable=0`.
- **CPU (`CPU=1`)**: `schedutil` `rate_limit_us=2000`, background `uclamp.max` caps (`50` / `60`).
- **Touch Boost (`TOUCHBOOST=0`)**: Disabled by default since HyperOS already boosts on touch (saves battery).
- **Debug Overhead Off (`DEBUG_OFF=1`)**: Disables `sched_schedstats` and `exception-trace`.

## Installation (No PC Needed)

1. **Remove old `CelestineKernel-Settings_V1` module first** (if installed) so modules do not conflict.
2. Download the latest zip from the [**Releases**](https://github.com/Cypher-Emm/munch-618-tweaks/releases) page (or from **Actions → Build Module Zip**).
3. Flash the zip in **BakaSU / KernelSU** and reboot (your `config.sh` is preserved on updates).
4. Open the **WebUI** button on the module card to control everything visually (the **Action** button also still prints a quick status summary).

## Live Bypass Charging (Termux Alternative)

```sh
# Turn bypass charging ON now (while plugged in)
su -c 'sh /data/adb/modules/munch618_tweaks/bypass.sh on'

# Turn manual bypass OFF (80% limit still applies if enabled)
su -c 'sh /data/adb/modules/munch618_tweaks/bypass.sh off'

# Check battery & bypass status
su -c 'sh /data/adb/modules/munch618_tweaks/bypass.sh status'
```

## Logs & Safe Mode

- Module log: `/data/adb/munch618_tweaks.log`
- KernelSU safe mode: press Volume Down repeatedly during boot to disable modules if needed.

## Rebuilding from Phone

Open the **Actions** tab on GitHub → **Build Module Zip** → **Run workflow**. You can optionally tick `create_release` to publish a new Release directly.
