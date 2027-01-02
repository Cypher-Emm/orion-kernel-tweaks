(() => {
  "use strict";

  const MODDIR = "/data/adb/modules/orion_kernel_tweaks";
  const CONFIG_PATH = `${MODDIR}/config.sh`;
  const LOG_PATH = "/data/adb/orion_kernel_tweaks.log";
  const PIDFILE = "/data/adb/orion_charge.pid";

  // Defaults: ONLY HIDE_BL and DISABLE_MODEM_RAMDUMP are ON.
  // All optional sections stay OFF and match underlying 6.18.71-Orion defaults.
  const DEFAULTS = {
    HIDE_BL: "1",
    CHARGE_LIMIT: "0",
    CUT_AT: "80",
    RESUME_AT: "75",
    BYPASS_MANUAL: "0",
    DISABLE_MODEM_RAMDUMP: "1",
    LOGGER: "0",
    NET: "0",
    TCP_CC: "",
    DEFAULT_QDISC: "",
    TCP_FASTOPEN: "",
    NETDEV_BACKLOG: "",
    SOMAXCONN: "",
    SYN_BACKLOG: "",
    FIN_TIMEOUT: "",
    VM: "0",
    SWAPPINESS: "",
    MGLRU_MIN_TTL: "",
    ZRAM: "0",
    ZRAM_ALGO: "",
    ZRAM_PERCENT: "0",
    IO: "0",
    IO_SCHED: "",
    READ_AHEAD: "",
    F2FS_CP_INTERVAL: "",
    CPU: "0",
    RATE_LIMIT_US: "",
    BG_UCLAMP_MAX: "",
    SYSBG_UCLAMP_MAX: "",
    TOUCHBOOST: "0",
    BOOST_UCLAMP: "40",
    BOOST_SECONDS: "1.5",
    DEBUG_OFF: "0",
  };

  const BOOL_KEYS = new Set([
    "HIDE_BL", "CHARGE_LIMIT", "BYPASS_MANUAL", "DISABLE_MODEM_RAMDUMP",
    "LOGGER", "NET", "VM", "ZRAM", "IO", "CPU", "TOUCHBOOST", "DEBUG_OFF",
  ]);

  const ALLOWED_SELECT = {
    TCP_CC: /^[a-z0-9_-]+$/i,
    DEFAULT_QDISC: /^(fq|fq_codel|pfifo_fast)$/,
    TCP_FASTOPEN: /^[0-3]$/,
    MGLRU_MIN_TTL: /^(0|500|1000|2000)$/,
    ZRAM_ALGO: /^(lz4|zstd|lzo-rle|lzo)$/,
    IO_SCHED: /^(mq-deadline|bfq|none)$/,
    READ_AHEAD: /^(128|256|512|1024)$/,
    RATE_LIMIT_US: /^(500|1000|2000|4000|10000)$/,
  };

  let savedCfg = { ...DEFAULTS };
  let draftCfg = { ...DEFAULTS };
  let cbCounter = 0;
  let toastTimer = null;

  const hasKsu = () => typeof window.ksu !== "undefined" && typeof window.ksu.exec === "function";

  function ksuExec(cmd) {
    return new Promise((resolve) => {
      if (!hasKsu()) {
        resolve({ errno: 1, stdout: "", stderr: "KernelSU WebUI API unavailable" });
        return;
      }
      const cbName = `__orion_cb_${Date.now()}_${cbCounter++}`;
      window[cbName] = (errno, stdout, stderr) => {
        delete window[cbName];
        resolve({
          errno: Number(errno) || 0,
          stdout: String(stdout ?? ""),
          stderr: String(stderr ?? ""),
        });
      };
      try {
        window.ksu.exec(cmd, "{}", cbName);
      } catch (err) {
        delete window[cbName];
        resolve({ errno: 1, stdout: "", stderr: String(err) });
      }
    });
  }

  function showToast(msg, kind = "") {
    if (hasKsu() && typeof window.ksu.toast === "function" && kind === "") {
      try { window.ksu.toast(msg); } catch (_) {}
    }
    const el = document.getElementById("toast-banner");
    el.textContent = msg;
    el.className = "banner" + (kind ? ` banner-${kind}` : "");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.add("hidden"), 3500);
  }

  function activeBracket(str) {
    const m = String(str || "").match(/\[([^\]]+)\]/);
    return m ? m[1] : (String(str || "").trim() || "--");
  }

  function setText(id, value, cls) {
    const el = document.getElementById(id);
    if (!el) return;
    el.textContent = value;
    if (cls !== undefined) {
      el.className = el.className.replace(/\b(ok|warn|accent|chip-ok|chip-warn|chip-muted)\b/g, "").trim();
      if (cls) el.classList.add(cls);
    }
  }

  function parseConfigText(text) {
    const out = { ...DEFAULTS };
    for (const raw of text.split(/\r?\n/)) {
      const line = raw.replace(/#.*$/, "").trim();
      if (!line) continue;
      const eq = line.indexOf("=");
      if (eq < 1) continue;
      const key = line.slice(0, eq).trim();
      if (!(key in DEFAULTS)) continue;
      let val = line.slice(eq + 1).trim();
      if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
        val = val.slice(1, -1);
      }
      out[key] = val;
    }
    return out;
  }

  function sanitizeConfig(cfg) {
    const clampInt = (v, min, max, fallback) => {
      const n = parseInt(v, 10);
      if (Number.isNaN(n)) return String(fallback);
      return String(Math.min(max, Math.max(min, n)));
    };
    const clampOptInt = (v, min, max) => {
      const s = String(v ?? "").trim();
      if (!s) return "";
      const n = parseInt(s, 10);
      if (Number.isNaN(n)) return "";
      return String(Math.min(max, Math.max(min, n)));
    };
    const c = { ...DEFAULTS };
    for (const k of BOOL_KEYS) {
      c[k] = cfg[k] === "1" ? "1" : "0";
    }
    c.CUT_AT = clampInt(cfg.CUT_AT, 50, 100, 80);
    c.RESUME_AT = clampInt(cfg.RESUME_AT, 40, Math.max(40, Number(c.CUT_AT) - 1), 75);
    c.NETDEV_BACKLOG = clampOptInt(cfg.NETDEV_BACKLOG, 256, 65536);
    c.SOMAXCONN = clampOptInt(cfg.SOMAXCONN, 128, 65536);
    c.SYN_BACKLOG = clampOptInt(cfg.SYN_BACKLOG, 128, 65536);
    c.FIN_TIMEOUT = clampOptInt(cfg.FIN_TIMEOUT, 5, 120);
    c.SWAPPINESS = clampOptInt(cfg.SWAPPINESS, 0, 200);
    const zp = parseInt(cfg.ZRAM_PERCENT, 10);
    c.ZRAM_PERCENT = (!Number.isNaN(zp) && zp >= 25 && zp <= 100) ? String(zp) : "0";
    c.BG_UCLAMP_MAX = clampOptInt(cfg.BG_UCLAMP_MAX, 10, 100);
    c.SYSBG_UCLAMP_MAX = clampOptInt(cfg.SYSBG_UCLAMP_MAX, 10, 100);
    c.BOOST_UCLAMP = clampInt(cfg.BOOST_UCLAMP, 10, 100, 40);

    const bsec = parseFloat(cfg.BOOST_SECONDS);
    c.BOOST_SECONDS = Number.isFinite(bsec) && bsec >= 0.5 && bsec <= 5 ? String(bsec) : "1.5";

    const f2fs = String(cfg.F2FS_CP_INTERVAL ?? "").trim();
    c.F2FS_CP_INTERVAL = /^\d+$/.test(f2fs) ? String(Math.min(600, parseInt(f2fs, 10))) : "";

    for (const [k, re] of Object.entries(ALLOWED_SELECT)) {
      const val = String(cfg[k] ?? "").trim();
      c[k] = val === "" ? "" : (re.test(val) ? val : DEFAULTS[k]);
    }
    return c;
  }

  function buildConfigFile(cfg) {
    const c = sanitizeConfig(cfg);
    return `# Orion Kernel Tweaks configuration
# Managed by WebUI or edit manually. 1 = enabled, 0 = disabled.
# Defaults: HIDE_BL and DISABLE_MODEM_RAMDUMP ON; everything else OFF.

# Bootloader locked property spoof (does not actually lock the bootloader)
HIDE_BL=${c.HIDE_BL}

# True bypass charging / charge limit (uses kernel battery/bypass_charging)
CHARGE_LIMIT=${c.CHARGE_LIMIT}
CUT_AT=${c.CUT_AT}
RESUME_AT=${c.RESUME_AT}
BYPASS_MANUAL=${c.BYPASS_MANUAL}

# Fast modem recovery (disable 62 MB Qualcomm SDX55 modem ramdumps on crash)
DISABLE_MODEM_RAMDUMP=${c.DISABLE_MODEM_RAMDUMP}

# Persistent crash & system logger (0 = off, 0 CPU)
LOGGER=${c.LOGGER}

# Network tuning (applied only when NET=1)
NET=${c.NET}
TCP_CC=${c.TCP_CC}
DEFAULT_QDISC=${c.DEFAULT_QDISC}
TCP_FASTOPEN=${c.TCP_FASTOPEN}
NETDEV_BACKLOG=${c.NETDEV_BACKLOG}
SOMAXCONN=${c.SOMAXCONN}
SYN_BACKLOG=${c.SYN_BACKLOG}
FIN_TIMEOUT=${c.FIN_TIMEOUT}

# Virtual memory & MGLRU (applied only when VM=1)
VM=${c.VM}
SWAPPINESS=${c.SWAPPINESS}
MGLRU_MIN_TTL=${c.MGLRU_MIN_TTL}

# ZRAM (applied at boot only when ZRAM=1)
ZRAM=${c.ZRAM}
ZRAM_ALGO=${c.ZRAM_ALGO}
ZRAM_PERCENT=${c.ZRAM_PERCENT}

# I/O tuning (applied only when IO=1)
IO=${c.IO}
IO_SCHED=${c.IO_SCHED}
READ_AHEAD=${c.READ_AHEAD}
F2FS_CP_INTERVAL=${c.F2FS_CP_INTERVAL}

# CPU tuning (applied only when CPU=1)
CPU=${c.CPU}
RATE_LIMIT_US=${c.RATE_LIMIT_US}
BG_UCLAMP_MAX=${c.BG_UCLAMP_MAX}
SYSBG_UCLAMP_MAX=${c.SYSBG_UCLAMP_MAX}

# Optional touch boost daemon (0 = off, zero CPU usage)
TOUCHBOOST=${c.TOUCHBOOST}
BOOST_UCLAMP=${c.BOOST_UCLAMP}
BOOST_SECONDS=${c.BOOST_SECONDS}

# Disable runtime debug/stats overhead (applied only when DEBUG_OFF=1)
DEBUG_OFF=${c.DEBUG_OFF}
`;
  }

  function updateSliderLabels() {
    setText("val-CUT_AT", `${draftCfg.CUT_AT}%`);
    setText("val-RESUME_AT", `${draftCfg.RESUME_AT}%`);
    setText("val-SWAPPINESS", draftCfg.SWAPPINESS || "Kernel default");
    setText("val-ZRAM_PERCENT", Number(draftCfg.ZRAM_PERCENT) >= 25 ? `${draftCfg.ZRAM_PERCENT}%` : "Default");
    setText("val-BG_UCLAMP_MAX", draftCfg.BG_UCLAMP_MAX ? (Number(draftCfg.BG_UCLAMP_MAX) >= 100 ? "max" : draftCfg.BG_UCLAMP_MAX) : "Kernel default");
    setText("val-SYSBG_UCLAMP_MAX", draftCfg.SYSBG_UCLAMP_MAX ? (Number(draftCfg.SYSBG_UCLAMP_MAX) >= 100 ? "max" : draftCfg.SYSBG_UCLAMP_MAX) : "Kernel default");
  }

  function syncSectionStates() {
    document.querySelectorAll("[data-section]").forEach((card) => {
      const k = card.dataset.section;
      card.classList.toggle("card-off", draftCfg[k] !== "1");
    });
    const limitOn = draftCfg.CHARGE_LIMIT === "1";
    const manualOn = draftCfg.BYPASS_MANUAL === "1";
    if (manualOn) {
      setText("charge-chip", "BYPASS", "chip-ok");
    } else if (limitOn) {
      setText("charge-chip", `${draftCfg.CUT_AT}% LIMIT`, "chip-ok");
    } else {
      setText("charge-chip", "OFF", "chip-muted");
    }
  }

  function populateForm(cfg) {
    document.querySelectorAll("[data-key]").forEach((el) => {
      const k = el.dataset.key;
      if (!(k in cfg)) return;
      if (el.type === "checkbox") {
        el.checked = cfg[k] === "1";
      } else {
        el.value = cfg[k];
      }
    });
    updateSliderLabels();
    syncSectionStates();
    updateDirtyBar();
  }

  function isDirty() {
    const a = sanitizeConfig(savedCfg);
    const b = sanitizeConfig(draftCfg);
    return Object.keys(DEFAULTS).some((k) => a[k] !== b[k]);
  }

  function updateDirtyBar() {
    document.getElementById("save-bar").classList.toggle("hidden", !isDirty());
  }

  function populateTcpOptions(availStr, currentValue) {
    const sel = document.getElementById("sel-TCP_CC");
    if (!sel || !availStr) return;
    const algos = availStr.trim().split(/\s+/).filter((a) => /^[a-z0-9_-]+$/i.test(a));
    if (!algos.length) return;
    const current = draftCfg.TCP_CC || currentValue || algos[0];
    if (!algos.includes(current)) algos.push(current);
    sel.innerHTML = "";
    for (const a of algos) {
      const opt = document.createElement("option");
      opt.value = a;
      opt.textContent = a;
      sel.appendChild(opt);
    }
    sel.value = current;
  }

  function applyStatus(raw) {
    const splitSection = (text, marker) => {
      const idx = text.indexOf(marker);
      if (idx === -1) return [text, ""];
      return [text.slice(0, idx), text.slice(idx + marker.length)];
    };

    const [beforeLog, logText] = splitSection(raw, "<<<LOG>>>\n");
    const [beforeCfg, cfgText] = splitSection(beforeLog, "<<<CONFIG>>>\n");
    const [kvPart, swapsText] = splitSection(beforeCfg, "<<<SWAPS>>>\n");

    const kv = {};
    for (const line of kvPart.split(/\r?\n/)) {
      const eq = line.indexOf("=");
      if (eq > 0) kv[line.slice(0, eq)] = line.slice(eq + 1).trim();
    }

    setText("kernel-line", kv.UNAME ? `Kernel ${kv.UNAME}` : "Kernel info unavailable");

    const tempC = kv.BAT_TEMP ? (Number(kv.BAT_TEMP) / 10).toFixed(1) : "--";
    setText("st-batt", kv.BAT_CAP ? `${kv.BAT_CAP}%` : "--%");
    setText("st-batt-sub", `${kv.BAT_STATUS || "--"} • ${tempC}°C`);

    const v = Number(kv.BAT_VOLT) || 0;
    const i = Math.abs(Number(kv.BAT_CURR) || 0);
    const watts = v && i ? ((v * i) / 1e12).toFixed(1) : "0.0";
    const plugged = kv.USB_PRESENT === "1";
    setText("st-pwr", `${watts} W`, plugged ? "accent" : "");
    setText("st-pwr-sub", plugged ? `Charger on${kv.USB_PWR ? ` (max ${kv.USB_PWR})` : ""}` : "Unplugged");

    const hasNode = kv.BYPASS_NODE === "1";
    const bypassOn = hasNode ? kv.BYPASS_VAL === "1" : kv.INPUT_SUSPEND === "1";
    setText("st-bypass", hasNode ? (bypassOn ? "ON" : "OFF") : "Fallback", bypassOn ? "ok" : (hasNode ? "" : "warn"));
    setText("bypass-chip", bypassOn ? "ON" : "OFF", bypassOn ? "chip-ok" : "chip-muted");

    const blGreen = kv.BL_STATE === "green" && kv.BL_LOCKED === "1" && kv.BL_VBMETA === "locked";
    setText("st-bl", blGreen ? "LOCKED" : (kv.BL_STATE || "--").toUpperCase(), blGreen ? "ok" : "warn");
    setText("st-bl-sub", `oem_unlock=${kv.OEM_ALLOWED || "--"}`);
    setText("bl-chip", blGreen ? "LOCKED" : (kv.BL_STATE || "--").toUpperCase(), blGreen ? "chip-ok" : "chip-warn");

    setText("p-bl-state", kv.BL_STATE || "--");
    setText("p-bl-locked", kv.BL_LOCKED || "--");
    setText("p-bl-vbmeta", kv.BL_VBMETA || "--");
    setText("p-bl-verity", kv.BL_VERITY || "--");

    const rdEnabled = kv.SSR_RAMDUMP || "--";
    const ssSvc = kv.SS_SVC || "--";
    const rdOff = rdEnabled === "0";
    setText("ramdump-chip", rdOff ? "FAST SSR" : (rdEnabled === "1" ? "DUMPING" : "--"), rdOff ? "chip-ok" : (rdEnabled === "1" ? "chip-warn" : "chip-muted"));
    setText("live-modem", `Live: enable_ramdumps=${rdEnabled} • ss_ramdump=${ssSvc}`);
    document.getElementById("ramdump-footer").classList.toggle("hidden", !rdOff);

    const ioActive = activeBracket(kv.IO_SCHED);
    const zramActive = activeBracket(kv.ZRAM_ALGO);
    setText("live-net", `Live: ${kv.TCP_CC || "--"} / ${kv.QDISC || "--"} / tfo=${kv.FASTOPEN || "--"} • backlog=${kv.NETDEV_BACKLOG || "--"} • somaxconn=${kv.SOMAXCONN || "--"} • syn=${kv.SYN_BACKLOG || "--"} • fin=${kv.FIN_TIMEOUT || "--"}s`);
    const mglruLive = kv.MGLRU || "disabled";
    const mglruText = mglruLive === "disabled" ? "disabled" : `${mglruLive} / ${kv.MGLRU_TTL || "--"} ms`;
    setText("live-vm", `Live: swappiness=${kv.SWAPPINESS || "--"} • page-cluster=${kv.PAGE_CLUSTER || "--"} • wmark=${kv.WMARK_SCALE || "--"} • mglru=${mglruLive}`);
    setText("live-zram", `Live: ${zramActive}${kv.ZRAM_MB ? ` • ${kv.ZRAM_MB} MB` : ""}`);
    setText("live-io", `Live: ${ioActive} / ${kv.READ_AHEAD || "--"} KB`);
    const rateText = (kv.RATE_UP || kv.RATE_DOWN)
      ? `${kv.RATE_UP || "--"}/${kv.RATE_DOWN || "--"} µs`
      : (kv.RATE_LIMIT ? `${kv.RATE_LIMIT} µs` : "--");
    setText("live-cpu", `Live: ${rateText} • bg=${kv.BG_UCLAMP || "--"} / sysbg=${kv.SYSBG_UCLAMP || "--"}`);
    setText("live-debug", `Live: schedstats=${kv.SCHEDSTATS || "--"} • exception-trace=${kv.EXC_TRACE || "--"}`);

    setText("lv-net", `${kv.TCP_CC || "--"} / ${kv.QDISC || "--"}`);
    setText("lv-tfo", kv.FASTOPEN || "--");
    setText("lv-swap", `${kv.SWAPPINESS || "--"} (pc=${kv.PAGE_CLUSTER || "--"}, wm=${kv.WMARK_SCALE || "--"})`);
    setText("lv-mglru", mglruText);
    setText("lv-zram", zramActive);
    setText("lv-io", `${ioActive} / ${kv.READ_AHEAD || "--"} KB`);
    setText("lv-rate", rateText);
    setText("lv-uclamp", `${kv.BG_UCLAMP || "--"} / ${kv.SYSBG_UCLAMP || "--"}`);
    setText("lv-usb", `present=${kv.USB_PRESENT || "--"} fast=${kv.USB_FAST || "--"} pd=${kv.USB_PD || "--"}`);
    setText("lv-flag", kv.MANUAL_FLAG || "unset");
    const logRun = kv.LOG_running === "1";
    const logPids = kv.LOG_pids || "0";
    const logSess = kv.LOG_sessions || "0";
    const logMb = ((Number(kv.LOG_size_kb) || 0) / 1024).toFixed(1);
    const logBr = kv.LOG_last_bootreason || "n/a";
    const kmsgKb = kv.LOG_kmsg_kb || "0";
    const lcatKb = kv.LOG_lcat_kb || "0";
    const radioKb = kv.LOG_radio_kb || "0";
    const snapKb = kv.LOG_snap_kb || "0";

    const logCard = document.getElementById("logger-card");
    const logStateEl = document.getElementById("logger-state-text");
    const liveLogEl = document.getElementById("live-logger");
    const bStart = document.getElementById("btn-logger-start");
    const bStop = document.getElementById("btn-logger-stop");

    logCard.classList.toggle("card-active", logRun);
    setText("logger-chip", logRun ? "RUNNING" : "STOPPED", logRun ? "chip-ok" : "chip-muted");
    logStateEl.classList.toggle("running", logRun);
    logStateEl.classList.remove("error");
    logStateEl.textContent = logRun
      ? `Active — kernel, Android & radio logging with self-restarting collectors (${logPids} PIDs)`
      : "Stopped — 0 background processes (0 CPU)";
    liveLogEl.classList.toggle("running", logRun);
    bStart.disabled = logRun;
    bStart.textContent = logRun ? "Running…" : "Start Logger";
    bStop.disabled = !logRun;
    bStop.classList.toggle("btn-danger", logRun);
    bStop.classList.toggle("btn-secondary", !logRun);

    setText(
      "live-logger",
      logRun
        ? `kmsg ${kmsgKb} KB • sys ${lcatKb} KB • radio ${radioKb} KB • snap ${snapKb} KB • Boot: ${logBr}`
        : `Sessions: ${logSess} • Total: ${logMb} MB • Boot: ${logBr}`
    );

    setText("lv-ramdump", `${rdEnabled} (${ssSvc})`);
    const activeList = [];
    if (kv.DAEMON_ACTIVE === "1") activeList.push("charge_daemon");
    if (logRun) activeList.push("logger");
    setText("lv-daemon", activeList.length ? activeList.join(", ") : "0 daemons (0 CPU)");

    setText("swaps-box", swapsText.trim() || "No swap info");
    setText("log-box", logText.trim() || "No log entries yet.");

    if (cfgText.trim()) {
      const parsed = parseConfigText(cfgText);
      const dirty = isDirty();
      savedCfg = parsed;
      if (!dirty) {
        draftCfg = { ...parsed };
        populateForm(draftCfg);
      }
    }
    setText(
      "st-bypass-sub",
      hasNode
        ? `Limit ${savedCfg.CHARGE_LIMIT === "1" ? `${savedCfg.CUT_AT}%/${savedCfg.RESUME_AT}%` : "off"}`
        : `input_suspend=${kv.INPUT_SUSPEND || "--"}`
    );
    populateTcpOptions(kv.TCP_AVAIL, kv.TCP_CC);
  }

  async function refresh() {
    const btn = document.getElementById("btn-refresh");
    btn.classList.add("spinning");
    if (!hasKsu()) {
      document.getElementById("env-banner").classList.remove("hidden");
      setText("kernel-line", "Preview Mode (no root bridge)");
      populateForm(draftCfg);
      btn.classList.remove("spinning");
      return;
    }

    // NOTE: Use rd() instead of r() — in Android mksh, "r" is a built-in alias for fc -s!
    const cmd = `
MODDIR=${MODDIR}
b=/sys/class/power_supply/battery
u=/sys/class/power_supply/usb
rd() { cat "$1" 2>/dev/null || echo ""; }
printf 'UNAME=%s\\n' "$(uname -r)"
printf 'BAT_CAP=%s\\n' "$(rd "$b/capacity")"
printf 'BAT_STATUS=%s\\n' "$(rd "$b/status")"
printf 'BAT_TEMP=%s\\n' "$(rd "$b/temp")"
printf 'BAT_VOLT=%s\\n' "$(rd "$b/voltage_now")"
printf 'BAT_CURR=%s\\n' "$(rd "$b/current_now")"
printf 'USB_PRESENT=%s\\n' "$(rd "$u/present")"
printf 'USB_FAST=%s\\n' "$(rd "$u/fastcharge_mode")"
printf 'USB_PD=%s\\n' "$(rd "$u/pd_authentication")"
printf 'USB_PWR=%s\\n' "$(rd "$u/power_max")"
[ -e "$b/bypass_charging" ] && printf 'BYPASS_NODE=1\\n' || printf 'BYPASS_NODE=0\\n'
printf 'BYPASS_VAL=%s\\n' "$(rd "$b/bypass_charging")"
printf 'INPUT_SUSPEND=%s\\n' "$(rd "$b/input_suspend")"
[ -f "$MODDIR/bypass.flag" ] && printf 'MANUAL_FLAG=%s\\n' "$(rd "$MODDIR/bypass.flag")" || printf 'MANUAL_FLAG=unset\\n'
printf 'SSR_RAMDUMP=%s\\n' "$(getprop persist.vendor.ssr.enable_ramdumps)"
printf 'SS_SVC=%s\\n' "$(getprop init.svc.vendor.ss_ramdump)"
printf 'TCP_CC=%s\\n' "$(rd /proc/sys/net/ipv4/tcp_congestion_control)"
printf 'TCP_AVAIL=%s\\n' "$(rd /proc/sys/net/ipv4/tcp_available_congestion_control)"
printf 'QDISC=%s\\n' "$(rd /proc/sys/net/core/default_qdisc)"
printf 'FASTOPEN=%s\\n' "$(rd /proc/sys/net/ipv4/tcp_fastopen)"
printf 'NETDEV_BACKLOG=%s\\n' "$(rd /proc/sys/net/core/netdev_max_backlog)"
printf 'SOMAXCONN=%s\\n' "$(rd /proc/sys/net/core/somaxconn)"
printf 'SYN_BACKLOG=%s\\n' "$(rd /proc/sys/net/ipv4/tcp_max_syn_backlog)"
printf 'FIN_TIMEOUT=%s\\n' "$(rd /proc/sys/net/ipv4/tcp_fin_timeout)"
printf 'SWAPPINESS=%s\\n' "$(rd /proc/sys/vm/swappiness)"
printf 'PAGE_CLUSTER=%s\\n' "$(rd /proc/sys/vm/page-cluster)"
printf 'WMARK_SCALE=%s\\n' "$(rd /proc/sys/vm/watermark_scale_factor)"
printf 'MGLRU=%s\\n' "$(rd /sys/kernel/mm/lru_gen/enabled)"
printf 'MGLRU_TTL=%s\\n' "$(rd /sys/kernel/mm/lru_gen/min_ttl_ms)"
printf 'ZRAM_ALGO=%s\\n' "$(rd /sys/block/zram0/comp_algorithm)"
ZBYTES=$(rd /sys/block/zram0/disksize)
[ -n "$ZBYTES" ] && printf 'ZRAM_MB=%s\\n' "$((ZBYTES / 1048576))" || printf 'ZRAM_MB=\\n'
printf 'IO_SCHED=%s\\n' "$(rd /sys/block/sda/queue/scheduler)"
printf 'READ_AHEAD=%s\\n' "$(rd /sys/block/sda/queue/read_ahead_kb)"
printf 'RATE_LIMIT=%s\\n' "$(rd /sys/devices/system/cpu/cpufreq/policy0/schedutil/rate_limit_us)"
printf 'RATE_UP=%s\\n' "$(rd /sys/devices/system/cpu/cpufreq/policy0/schedutil/up_rate_limit_us)"
printf 'RATE_DOWN=%s\\n' "$(rd /sys/devices/system/cpu/cpufreq/policy0/schedutil/down_rate_limit_us)"
printf 'BG_UCLAMP=%s\\n' "$(rd /dev/cpuctl/background/cpu.uclamp.max)"
printf 'SYSBG_UCLAMP=%s\\n' "$(rd /dev/cpuctl/system-background/cpu.uclamp.max)"
printf 'SCHEDSTATS=%s\\n' "$(rd /proc/sys/kernel/sched_schedstats)"
printf 'EXC_TRACE=%s\\n' "$(rd /proc/sys/debug/exception-trace)"
printf 'BL_STATE=%s\\n' "$(getprop ro.boot.verifiedbootstate)"
printf 'BL_LOCKED=%s\\n' "$(getprop ro.boot.flash.locked)"
printf 'BL_VBMETA=%s\\n' "$(getprop ro.boot.vbmeta.device_state)"
printf 'BL_VERITY=%s\\n' "$(getprop ro.boot.veritymode)"
printf 'OEM_ALLOWED=%s\\n' "$(getprop sys.oem_unlock_allowed)"
if [ -f ${PIDFILE} ] && kill -0 "$(cat ${PIDFILE} 2>/dev/null)" 2>/dev/null; then
  printf 'DAEMON_ACTIVE=1\\n'
else
  printf 'DAEMON_ACTIVE=0\\n'
fi
if [ -f "$MODDIR/logger.sh" ]; then
  sh "$MODDIR/logger.sh" status 2>/dev/null | while IFS= read -r l; do
    [ -n "$l" ] && printf 'LOG_%s\\n' "$l"
  done
else
  printf 'LOG_running=0\\n'
fi
printf '<<<SWAPS>>>\\n'
cat /proc/swaps 2>/dev/null
printf '<<<CONFIG>>>\\n'
cat "$MODDIR/config.sh" 2>/dev/null
printf '<<<LOG>>>\\n'
tail -n 60 ${LOG_PATH} 2>/dev/null
`;
    const res = await ksuExec(cmd);
    if (res.errno === 0 && res.stdout) {
      applyStatus(res.stdout);
    } else {
      showToast(res.stderr || "Failed to read system status", "err");
    }
    btn.classList.remove("spinning");
  }

  async function toggleBypass(on) {
    if (!hasKsu()) {
      showToast("Open in BakaSU / KernelSU to toggle bypass", "warn");
      return;
    }
    const bOn = document.getElementById("btn-bypass-on");
    const bOff = document.getElementById("btn-bypass-off");
    bOn.disabled = true;
    bOff.disabled = true;
    const res = await ksuExec(`sh ${MODDIR}/bypass.sh ${on ? "on" : "off"}`);
    bOn.disabled = false;
    bOff.disabled = false;
    const firstLine = (res.stdout || res.stderr || "").split(/\r?\n/)[0].trim();
    if (res.errno === 0) {
      showToast(firstLine || (on ? "Bypass charging ON" : "Bypass charging OFF"), "ok");
    } else {
      showToast(firstLine || "Bypass command failed", "err");
    }
    await refresh();
  }

  async function restoreRamdumpDefault() {
    if (!hasKsu()) return;
    draftCfg.DISABLE_MODEM_RAMDUMP = "0";
    populateForm(draftCfg);
    await saveConfig(false);
    await ksuExec(`setprop persist.vendor.ssr.enable_ramdumps 1; [ -e /sys/module/subsystem_restart/parameters/enable_ramdumps ] && echo 1 > /sys/module/subsystem_restart/parameters/enable_ramdumps 2>/dev/null || true`);
    showToast("Restored persist.vendor.ssr.enable_ramdumps=1 (reboot to restart ss_ramdump)", "ok");
    await refresh();
  }

  async function saveConfig(applyNow) {
    const clean = sanitizeConfig(draftCfg);
    const content = buildConfigFile(clean);
    if (!hasKsu()) {
      savedCfg = { ...clean };
      draftCfg = { ...clean };
      updateDirtyBar();
      showToast("Preview only: config validated locally", "warn");
      return;
    }
    const bSave = document.getElementById("btn-save");
    const bApply = document.getElementById("btn-save-apply");
    bSave.disabled = true;
    bApply.disabled = true;

    const writeCmd = `cat <<'ORION_CFG_EOF' > ${CONFIG_PATH}.tmp
${content}ORION_CFG_EOF
chmod 0644 ${CONFIG_PATH}.tmp && mv ${CONFIG_PATH}.tmp ${CONFIG_PATH}`;

    const wRes = await ksuExec(writeCmd);
    if (wRes.errno !== 0) {
      bSave.disabled = false;
      bApply.disabled = false;
      showToast(wRes.stderr || "Failed to save config.sh", "err");
      return;
    }

    savedCfg = { ...clean };
    draftCfg = { ...clean };
    populateForm(draftCfg);

    if (applyNow) {
      const aRes = await ksuExec(`sh ${MODDIR}/service.sh --apply-now`);
      bSave.disabled = false;
      bApply.disabled = false;
      if (aRes.errno === 0) {
        showToast("Saved & applied live (ZRAM/BL/touchboost need reboot)", "ok");
      } else {
        showToast("Saved, but live apply returned an error", "warn");
      }
      await refresh();
    } else {
      bSave.disabled = false;
      bApply.disabled = false;
      showToast("Saved config.sh", "ok");
      await refresh();
    }
  }

  async function toggleLogger(on) {
    if (!hasKsu()) {
      showToast("Open in BakaSU / KernelSU to toggle logger", "warn");
      return;
    }
    const bStart = document.getElementById("btn-logger-start");
    const bStop = document.getElementById("btn-logger-stop");
    bStart.disabled = true;
    bStop.disabled = true;
    bStart.textContent = on ? "Starting…" : "Start Logger";
    bStop.textContent = on ? "Stop Logger" : "Stopping…";

    // Persist LOGGER=1/0 so logging auto-resumes after a random reboot,
    // without silently saving unrelated unsaved tuning changes.
    const nextVal = on ? "1" : "0";
    const persistCfg = sanitizeConfig({ ...savedCfg, LOGGER: nextVal });
    const content = buildConfigFile(persistCfg);
    const writeCmd = `cat <<'ORION_CFG_EOF' > ${CONFIG_PATH}.tmp
${content}ORION_CFG_EOF
chmod 0644 ${CONFIG_PATH}.tmp && mv ${CONFIG_PATH}.tmp ${CONFIG_PATH}`;
    const wRes = await ksuExec(writeCmd);
    if (wRes.errno === 0) {
      savedCfg.LOGGER = nextVal;
      draftCfg.LOGGER = nextVal;
      updateDirtyBar();
    }

    const res = await ksuExec(`sh ${MODDIR}/logger.sh ${on ? "start" : "stop"}`);
    bStart.disabled = false;
    bStop.disabled = false;
    bStart.textContent = "Start Logger";
    bStop.textContent = "Stop Logger";

    const out = (res.stdout || res.stderr || "").trim();
    const firstLine = out.split(/\r?\n/)[0].trim();
    if (res.errno === 0) {
      showToast(firstLine || (on ? "Logger started" : "Logger stopped"), "ok");
    } else {
      const errMsg = firstLine || `Logger failed (exit ${res.errno})`;
      setText("logger-state-text", `Error — ${errMsg}`);
      showToast(errMsg, "err");
    }
    await refresh();
  }

  async function exportLogs() {
    if (!hasKsu()) {
      showToast("Open in BakaSU / KernelSU to export logs", "warn");
      return;
    }
    const btn = document.getElementById("btn-logger-export");
    btn.disabled = true;
    const res = await ksuExec(`sh ${MODDIR}/logger.sh export`);
    btn.disabled = false;
    const msg = (res.stdout || res.stderr || "").split(/\r?\n/)[0].trim();
    showToast(msg || "Export complete", res.errno === 0 ? "ok" : "err");
  }

  async function clearLogger() {
    if (!hasKsu()) return;
    const res = await ksuExec(`sh ${MODDIR}/logger.sh clear`);
    const msg = (res.stdout || res.stderr || "").split(/\r?\n/)[0].trim();
    showToast(msg || "Logs cleared", res.errno === 0 ? "ok" : "err");
    await refresh();
  }

  function wireEvents() {
    document.querySelectorAll(".tab").forEach((tab) => {
      tab.addEventListener("click", () => {
        const target = tab.dataset.tab;
        document.querySelectorAll(".tab").forEach((t) => {
          const active = t === tab;
          t.classList.toggle("active", active);
          t.setAttribute("aria-selected", String(active));
        });
        document.querySelectorAll(".tab-panel").forEach((p) => {
          p.classList.toggle("active", p.id === `tab-${target}`);
        });
      });
    });

    document.querySelectorAll("[data-key]").forEach((el) => {
      const evt = el.type === "range" ? "input" : "change";
      el.addEventListener(evt, () => {
        const k = el.dataset.key;
        draftCfg[k] = el.type === "checkbox" ? (el.checked ? "1" : "0") : el.value;
        if (k === "CUT_AT" && Number(draftCfg.RESUME_AT) >= Number(draftCfg.CUT_AT)) {
          draftCfg.RESUME_AT = String(Math.max(40, Number(draftCfg.CUT_AT) - 1));
          const rEl = document.querySelector('[data-key="RESUME_AT"]');
          if (rEl) rEl.value = draftCfg.RESUME_AT;
        }
        if (k === "RESUME_AT" && Number(draftCfg.RESUME_AT) >= Number(draftCfg.CUT_AT)) {
          draftCfg.CUT_AT = String(Math.min(100, Number(draftCfg.RESUME_AT) + 1));
          const cEl = document.querySelector('[data-key="CUT_AT"]');
          if (cEl) cEl.value = draftCfg.CUT_AT;
        }
        updateSliderLabels();
        syncSectionStates();
        updateDirtyBar();
      });
    });

    document.getElementById("btn-refresh").addEventListener("click", refresh);
    document.getElementById("btn-bypass-on").addEventListener("click", () => toggleBypass(true));
    document.getElementById("btn-bypass-off").addEventListener("click", () => toggleBypass(false));
    document.getElementById("btn-restore-ramdump").addEventListener("click", restoreRamdumpDefault);
    document.getElementById("btn-logger-start").addEventListener("click", () => toggleLogger(true));
    document.getElementById("btn-logger-stop").addEventListener("click", () => toggleLogger(false));
    document.getElementById("btn-logger-export").addEventListener("click", exportLogs);
    document.getElementById("btn-logger-clear").addEventListener("click", clearLogger);
    document.getElementById("btn-save").addEventListener("click", () => saveConfig(false));
    document.getElementById("btn-save-apply").addEventListener("click", () => saveConfig(true));
    document.getElementById("btn-reset").addEventListener("click", () => {
      // Reset tuning without silently disabling a logger the user explicitly enabled.
      const loggerState = savedCfg.LOGGER;
      draftCfg = { ...DEFAULTS, LOGGER: loggerState };
      populateForm(draftCfg);
      showToast("Defaults loaded (logger state preserved; BL + Modem Recovery ON) — tap Save & Apply");
    });
    document.getElementById("btn-clear-log").addEventListener("click", async () => {
      if (!hasKsu()) return;
      await ksuExec(`: > ${LOG_PATH}`);
      showToast("Log cleared", "ok");
      await refresh();
    });
  }

  wireEvents();
  refresh();
})();
