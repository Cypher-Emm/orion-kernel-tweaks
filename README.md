# Munch 6.18 Tweaks

Custom KernelSU / BakaSU tweaks module with a built-in **offline WebUI**, tailored for the POCO F4 (`munch`) **Linux 6.18 SuSFS** kernel (`final-tests` branch of [`Cypher-Emm/kernel_munch-6.18`](https://github.com/Cypher-Emm/kernel_munch-6.18)).

## Defaults (Zero Idle CPU)

- **Only Bootloader Locked Spoof (`HIDE_BL=1`) is ON by default.**
- **Every other toggle starts OFF (`0`)** so your ROM/kernel defaults remain untouched and **zero background daemons** run (`0 CPU`).
- Opening the WebUI reads live kernel values **once** (no background polling loop), so you can inspect everything with zero ongoing CPU usage.

## Features (All Opt-In via WebUI)

- **Built-in WebUI (`webroot/`)**: Control everything straight from the **WebUI / Open** button on the module card in BakaSU / KernelSU — 100% offline.
  - **Overview:** Live battery/power/temp/bypass/bootloader status cards, instant Bypass Charging ON/OFF toggle, charge limit sliders (default values `80%`/`75%` when enabled), Bootloader Spoof toggle, and **Fast Modem Recovery** toggle.
  - **Tuning:** Live value pills on every card (`TCP/qdisc`, `swappiness/MGLRU`, `ZRAM`, `I/O`, `CPU/uclamp`, `debug stats`), optional tuning toggles, and Reset Defaults.
  - **Status & Log:** Full active kernel readout, daemon CPU status, `/proc/swaps`, and module log viewer.
- **Fast Modem Recovery (`DISABLE_MODEM_RAMDUMP=0`)**: Optional toggle that sets `persist.vendor.ssr.enable_ramdumps=0` and stops `vendor.ss_ramdump` to skip the 62 MB SDX55 modem dump pause on crash (speeds up recovery and saves storage; does not stop closed-source `VPEv6` modem firmware crashes). Includes a **Restore Default (1)** button.
- **True Bypass Charging / Charge Limit (`CHARGE_LIMIT=0`, `CUT_AT=80`, `RESUME_AT=75`, `BYPASS_MANUAL=0`)**: Uses kernel `/sys/class/power_supply/battery/bypass_charging` (falls back to `input_suspend` if missing). `charge_daemon` only runs when enabled and exits automatically when turned off.
- **Bootloader Locked Spoof (`HIDE_BL=1`)**: Spoofs verified boot / bootloader lock properties to `green` / `locked` / `enforcing` via `resetprop -n` at boot, plus `sys.oem_unlock_allowed=0`.
- **Network / VM / ZRAM / I/O / CPU / Touch Boost / Debug Overhead**: All optional, off by default, displaying live values right on each card.

## Installation (No PC Needed)

1. Download the latest zip from the [**Releases**](https://github.com/Cypher-Emm/munch-618-tweaks/releases) page.
2. Flash in **BakaSU / KernelSU** and reboot (upgrading from `v1.1.0` keeps your existing `config.sh`; tap **Reset Defaults → Save & Apply** inside the WebUI if you want the new all-off defaults).
3. Tap **WebUI** on the module card to view live values and toggle any feature on or off.

## Live Bypass Charging (Termux Alternative)

```sh
su -c 'sh /data/adb/modules/munch618_tweaks/bypass.sh on'
su -c 'sh /data/adb/modules/munch618_tweaks/bypass.sh off'
su -c 'sh /data/adb/modules/munch618_tweaks/bypass.sh status'
```
