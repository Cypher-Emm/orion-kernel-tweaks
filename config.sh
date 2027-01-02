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
TCP_CC=                 # Empty = inherit live kernel/ROM value
DEFAULT_QDISC=                 # Empty = inherit live kernel/ROM value
TCP_FASTOPEN=                 # Empty = inherit live kernel/ROM value
NETDEV_BACKLOG=                 # Empty = inherit live kernel/ROM value
SOMAXCONN=                 # Empty = inherit live kernel/ROM value
SYN_BACKLOG=                 # Empty = inherit live kernel/ROM value
FIN_TIMEOUT=                 # Empty = inherit live kernel/ROM value

# Virtual memory (applied only when VM=1; MGLRU is disabled on Orion 6.18)
VM=0
SWAPPINESS=                 # Empty = inherit live kernel/ROM value
MGLRU_MIN_TTL=                 # Optional; only used if kernel exposes lru_gen

# ZRAM (applied at boot only when ZRAM=1; values match kernel/ROM defaults)
ZRAM=0
ZRAM_ALGO=                 # Empty = inherit live kernel/ROM value
ZRAM_PERCENT=0          # 0 = keep ROM/kernel default size (2048 MB); else 25-100%

# I/O tuning (applied only when IO=1; values match kernel defaults)
IO=0
IO_SCHED=                 # Empty = inherit live kernel/ROM value
READ_AHEAD=                 # Empty = inherit live kernel/ROM value
F2FS_CP_INTERVAL=       # Empty = keep kernel default

# CPU tuning (applied only when CPU=1; values match kernel defaults)
CPU=0
RATE_LIMIT_US=                 # Empty = inherit live kernel/ROM value
BG_UCLAMP_MAX=                 # Empty = inherit live kernel/ROM value
SYSBG_UCLAMP_MAX=                 # Empty = inherit live kernel/ROM value

# Optional touch boost daemon (0 = off, zero CPU usage)
TOUCHBOOST=0
BOOST_UCLAMP=40
BOOST_SECONDS=1.5

# Disable runtime debug/stats overhead (applied only when DEBUG_OFF=1)
DEBUG_OFF=0
