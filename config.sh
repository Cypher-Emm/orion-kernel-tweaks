# Orion Kernel Tweaks configuration
# 1 = enabled, 0 = disabled.
# Defaults: ONLY HIDE_BL and DISABLE_MODEM_RAMDUMP are ON.
# Every other toggle is OFF and pre-filled with the underlying Orion Kernel
# defaults (6.18.71-Orion) so nothing changes unless you enable a section.

# Bootloader locked property spoof (does not actually lock the bootloader)
HIDE_BL=1

# Fast modem recovery (disable 62 MB Qualcomm SDX55 modem ramdumps on crash)
DISABLE_MODEM_RAMDUMP=1

# Persistent crash & system logger (0 = off, 0 CPU; live start/stop in WebUI)
LOGGER=0

# True bypass charging / charge limit (uses kernel battery/bypass_charging)
CHARGE_LIMIT=0
CUT_AT=80               # Enable bypass charging at or above this %
RESUME_AT=75            # Resume charging at or below this %
BYPASS_MANUAL=0         # 1 = force bypass charging on whenever plugged in

# Network tuning (applied only when NET=1; values match kernel defaults)
NET=0
TCP_CC=cubic            # Kernel default: cubic (options: cubic / bbr / reno)
DEFAULT_QDISC=pfifo_fast # Kernel default: pfifo_fast (options: pfifo_fast / fq / fq_codel)
TCP_FASTOPEN=1          # Kernel default: 1 (options: 0 / 1 / 2 / 3)
NETDEV_BACKLOG=         # Empty = keep kernel default
SOMAXCONN=              # Empty = keep kernel default
SYN_BACKLOG=            # Empty = keep kernel default
FIN_TIMEOUT=            # Empty = keep kernel default

# Virtual memory & MGLRU (applied only when VM=1; values match kernel defaults)
VM=0
SWAPPINESS=60           # Kernel default: 60
MGLRU_MIN_TTL=0         # Kernel default: 0 ms

# ZRAM (applied at boot only when ZRAM=1; values match kernel/ROM defaults)
ZRAM=0
ZRAM_ALGO=lzo-rle       # Kernel/ROM default: lzo-rle (options: lzo-rle / lz4 / zstd)
ZRAM_PERCENT=0          # 0 = keep ROM/kernel default size (2048 MB); else 25-100%

# I/O tuning (applied only when IO=1; values match kernel defaults)
IO=0
IO_SCHED=mq-deadline    # Kernel default: mq-deadline (options: mq-deadline / bfq / none)
READ_AHEAD=128          # Kernel default: 128 KB
F2FS_CP_INTERVAL=       # Empty = keep kernel default

# CPU tuning (applied only when CPU=1; values match kernel defaults)
CPU=0
RATE_LIMIT_US=1000      # Kernel default: 1000 us
BG_UCLAMP_MAX=100       # 100 = max (no cap, kernel default)
SYSBG_UCLAMP_MAX=100    # 100 = max (no cap, kernel default)

# Optional touch boost daemon (0 = off, zero CPU usage)
TOUCHBOOST=0
BOOST_UCLAMP=40
BOOST_SECONDS=1.5

# Disable runtime debug/stats overhead (applied only when DEBUG_OFF=1)
DEBUG_OFF=0
