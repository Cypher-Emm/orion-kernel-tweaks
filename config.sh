# Munch 6.18 Tweaks configuration
# 1 = enabled, 0 = disabled. Reboot after editing (except bypass.sh live toggle).

# Bootloader locked property spoof (does not actually lock the bootloader)
HIDE_BL=1

# True bypass charging / 80% charge limit (uses kernel battery/bypass_charging)
CHARGE_LIMIT=1
CUT_AT=80               # Enable bypass charging at or above this %
RESUME_AT=75            # Resume charging at or below this %
BYPASS_MANUAL=0         # 1 = force bypass charging on whenever plugged in

# Network tuning (BBR + FQ are built into the 6.18 kernel)
NET=1
TCP_CC=bbr              # bbr / cubic / reno
DEFAULT_QDISC=fq
TCP_FASTOPEN=3
NETDEV_BACKLOG=5000
SOMAXCONN=4096
SYN_BACKLOG=4096
FIN_TIMEOUT=20

# Virtual memory & MGLRU
VM=1
SWAPPINESS=100          # Works well with lz4 ZRAM + MGLRU
MGLRU_MIN_TTL=1000      # ms, 0 = disabled

# ZRAM
ZRAM=1
ZRAM_ALGO=lz4           # lz4 (fast, low battery) / zstd (more compression) / lzo-rle
ZRAM_PERCENT=50         # Percent of MemTotal

# I/O tuning (UFS 3.1)
IO=1
IO_SCHED=mq-deadline    # mq-deadline / bfq
READ_AHEAD=256
F2FS_CP_INTERVAL=       # Empty = kernel default

# CPU tuning
CPU=1
RATE_LIMIT_US=2000      # schedutil rate limit (2000 balances battery & snappiness)
BG_UCLAMP_MAX=50        # Background app cap
SYSBG_UCLAMP_MAX=60     # System-background cap

# Optional touch boost daemon (0 recommended: HyperOS already boosts on touch)
TOUCHBOOST=0
BOOST_UCLAMP=40
BOOST_SECONDS=1.5

# Disable runtime debug/stats overhead
DEBUG_OFF=1
