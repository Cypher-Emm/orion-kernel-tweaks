# Orion Kernel Tweaks configuration
# 1 = enabled, 0 = disabled.
# Defaults: HIDE_BL and DISABLE_MODEM_RAMDUMP are ON; everything else is OFF.
# Leaving optional toggles off keeps kernel/ROM defaults with zero idle CPU usage.

# Bootloader locked property spoof (does not actually lock the bootloader)
HIDE_BL=1

# Fast modem recovery (disable 62 MB Qualcomm SDX55 modem ramdumps on crash)
DISABLE_MODEM_RAMDUMP=1

# Persistent crash & system logger (0 = off, 0 CPU; captures /dev/kmsg, crash/system/radio logcat & 60s snapshots)
LOGGER=0

# True bypass charging / charge limit (uses kernel battery/bypass_charging)
CHARGE_LIMIT=0
CUT_AT=80               # Enable bypass charging at or above this %
RESUME_AT=75            # Resume charging at or below this %
BYPASS_MANUAL=0         # 1 = force bypass charging on whenever plugged in

# Network tuning (applied only when NET=1)
NET=0
TCP_CC=bbr              # bbr / cubic / reno
DEFAULT_QDISC=fq
TCP_FASTOPEN=3
NETDEV_BACKLOG=5000
SOMAXCONN=4096
SYN_BACKLOG=4096
FIN_TIMEOUT=20

# Virtual memory & MGLRU (applied only when VM=1)
VM=0
SWAPPINESS=100
MGLRU_MIN_TTL=1000      # ms, 0 = disabled

# ZRAM (applied at boot only when ZRAM=1)
ZRAM=0
ZRAM_ALGO=lz4           # lz4 / zstd / lzo-rle
ZRAM_PERCENT=50         # Percent of MemTotal

# I/O tuning (applied only when IO=1)
IO=0
IO_SCHED=mq-deadline    # mq-deadline / bfq / none
READ_AHEAD=256
F2FS_CP_INTERVAL=       # Empty = kernel default

# CPU tuning (applied only when CPU=1)
CPU=0
RATE_LIMIT_US=2000
BG_UCLAMP_MAX=50
SYSBG_UCLAMP_MAX=60

# Optional touch boost daemon (0 = off, zero CPU usage)
TOUCHBOOST=0
BOOST_UCLAMP=40
BOOST_SECONDS=1.5

# Disable runtime debug/stats overhead (applied only when DEBUG_OFF=1)
DEBUG_OFF=0
