# Orion Kernel Tweaks

Companion KernelSU / BakaSU tweaks module with a built-in **offline WebUI** for [**Orion Kernel**](https://github.com/Cypher-Emm/orion-kernel-munch) on the **POCO F4 (`munch`)**.

## Defaults (Zero Idle CPU)

- **ON by default:**
  - **Bootloader Locked Spoof (`HIDE_BL=1`)** — spoofs verified boot / bootloader lock props to `green` / `locked` / `enforcing` at boot (does not actually relock the bootloader).
  - **Fast Modem Recovery (`DISABLE_MODEM_RAMDUMP=1`)** — sets `persist.vendor.ssr.enable_ramdumps=0` and stops `vendor.ss_ramdump` to skip the 62 MB SDX55 modem dump pause on crash so mobile signal recovers faster.
- **OFF by default:** Every other toggle starts `0` (ROM/kernel defaults untouched, **0 background daemons, 0 idle CPU**).
- Opening the WebUI reads live kernel values **once** (no background polling loop).

## Features

- **Offline WebUI (`webroot/`):** Open straight from the **WebUI** button on the module card in BakaSU / KernelSU.
  - **Overview:** Live Battery / Power / Temp / Bypass / Bootloader Spoof / Modem Ramdump cards, instant **Bypass Charging ON/OFF**, optional charge limit sliders (`80%` / `75%` defaults), and **Restore Default (1)** button for modem ramdumps.
  - **Tuning:** Live `Live: ...` value pills on every card (`TCP/qdisc`, `swappiness/MGLRU`, `ZRAM`, `I/O`, `CPU/uclamp`, `debug stats`) + optional tuning toggles & **Reset Defaults**.
  - **Status & Log:** Active kernel values, background daemon CPU status, `/proc/swaps`, and module log viewer.
- **Fast Modem Recovery (`DISABLE_MODEM_RAMDUMP=1`):** Sets `persist.vendor.ssr.enable_ramdumps=0` and stops `vendor.ss_ramdump` to skip the 62 MB SDX55 modem dump pause on crash.
- **Persistent Crash Logger (`LOGGER=0`, OFF by default):** Live ON/OFF from WebUI (no reboot needed; ON is saved in `config.sh` and automatically resumes at boot until explicitly turned OFF). Runs detached from the WebUI/root-manager activity and each collector restarts itself only if its own logging process exits (no periodic watchdog polling). Records `/dev/kmsg`, Android `main`/`crash`/`system`/`events` and `radio` logcat buffers, 60s health snapshots, boot reasons, and available previous-boot `/sys/fs/pstore`/ramoops or `/proc/last_kmsg` artifacts to `/data/adb/orion_logs/`. Keeps up to 5 active sessions and exports to `/sdcard/Download/` in 1 tap. Hard power loss or a kernel lockup can still prevent the final buffered events from reaching storage; previous-boot artifacts are captured on the next boot when the kernel exposes them.
- **True Bypass Charging / Charge Limit:** Uses `/sys/class/power_supply/battery/bypass_charging` (falls back to `input_suspend` if missing). `charge_daemon` only runs when enabled and exits automatically when turned off.
- **Branches:**
  - **`main`** — production releases (every manual workflow run creates a GitHub Release with changelog)
  - **`test`** — testing branch (workflow runs upload build artifact only, no Release)

## Installation (No PC Needed)

1. Remove any older tweaks module (`CelestineKernel-Settings_V1` or `Munch 6.18 Tweaks`) first so modules do not conflict.
2. Download `Orion-Kernel-Tweaks-v1.0.0.zip` from [**Releases**](https://github.com/Cypher-Emm/orion-kernel-tweaks/releases).
3. Flash in **BakaSU / KernelSU** and reboot.
4. Tap **WebUI** on the module card anytime to inspect live values and toggle features.

## Live Bypass Charging (Termux Alternative)

```sh
su -c 'sh /data/adb/modules/orion_kernel_tweaks/bypass.sh on'
su -c 'sh /data/adb/modules/orion_kernel_tweaks/bypass.sh off'
su -c 'sh /data/adb/modules/orion_kernel_tweaks/bypass.sh status'
```

## Credits

- Built for [**Orion Kernel**](https://github.com/Cypher-Emm/orion-kernel-munch) (base Linux 6.18 POCO F4 port by [olzhas0986](https://github.com/olzhas0986/kernel_munch-6.18))
- Bootloader spoof & tuning concept inspired by `CelestineKernel-Settings_V1`
