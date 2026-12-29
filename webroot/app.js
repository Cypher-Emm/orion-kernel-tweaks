(() => {
  "use strict";

  const MODDIR = "/data/adb/modules/munch618_tweaks";
  const CONFIG_PATH = `${MODDIR}/config.sh`;
  const LOG_PATH = "/data/adb/munch618_tweaks.log";

  const DEFAULTS = {
    HIDE_BL: "1",
    CHARGE_LIMIT: "1",
    CUT_AT: "80",
    RESUME_AT: "75",
    BYPASS_MANUAL: "0",
    NET: "1",
    TCP_CC: "bbr",
    DEFAULT_QDISC: "fq",
    TCP_FASTOPEN: "3",
    NETDEV_BACKLOG: "5000",
    SOMAXCONN: "4096",
    SYN_BACKLOG: "4096",
    FIN_TIMEOUT: "20",
    VM: "1",
    SWAPPINESS: "100",
    MGLRU_MIN_TTL: "1000",
    ZRAM: "1",
    ZRAM_ALGO: "lz4",
    ZRAM_PERCENT: "50",
    IO: "1",
    IO_SCHED: "mq-deadline",
    READ_AHEAD: "256",
    F2FS_CP_INTERVAL: "",
    CPU: "1",
    RATE_LIMIT_US: "2000",
    BG_UCLAMP_MAX: "50",
    SYSBG_UCLAMP_MAX: "60",
    TOUCHBOOST: "0",
    BOOST_UCLAMP: "40",
    BOOST_SECONDS: "1.5",
    DEBUG_OFF: "1",
  };

  const BOOL_KEYS = new Set([
    "HIDE_BL", "CHARGE_LIMIT", "BYPASS_MANUAL", "NET", "VM", "ZRAM",
    "IO", "CPU", "TOUCHBOOST", "DEBUG_OFF",
  ]);

  const ALLOWED_SELECT = {
    TCP_CC: /^[a-z0-9_-]+$/i,
    DEFAULT_QDISC: /^(fq|fq_codel|pfifo_fast)$/,
    TCP_FASTOPEN: /^[0-3]$/,
    MGLRU_MIN_TTL: /^(0|500|1000|2000)$/,
    ZRAM_ALGO: /^(lz4|zstd|lzo-rle|lzo)$/,
    IO_SCHED: /^(mq-deadline|bfq|none)$/,
    READ_AHEAD: /^(128|256|512|1024)$/,
    RATE_LIMIT_US: /^(1000|2000|4000|10000)$/,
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
      const cbName = `__munch_cb_${Date.now()}_${cbCounter++}`;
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
    const c = { ...DEFAULTS };
    for (const k of BOOL_KEYS) {
      c[k] = cfg[k] === "1" ? "1" : "0";
    }
    c.CUT_AT = clampInt(cfg.CUT_AT, 50, 100, 80);
    c.RESUME_AT = clampInt(cfg.RESUME_AT, 40, Math.max(40, Number(c.CUT_AT) - 1), 75);
    c.NETDEV_BACKLOG = clampInt(cfg.NETDEV_BACKLOG, 256, 65536, 5000);
    c.SOMAXCONN = clampInt(cfg.SOMAXCONN, 128, 65536, 4096);
    c.SYN_BACKLOG = clampInt(cfg.SYN_BACKLOG, 128, 65536, 4096);
    c.FIN_TIMEOUT = clampInt(cfg.FIN_TIMEOUT, 5, 120, 20);
    c.SWAPPINESS = clampInt(cfg.SWAPPINESS, 0, 200, 100);
    c.ZRAM_PERCENT = clampInt(cfg.ZRAM_PERCENT, 25, 100, 50);
    c.BG_UCLAMP_MAX = clampInt(cfg.BG_UCLAMP_MAX, 10, 100, 50);
    c.SYSBG_UCLAMP_MAX = clampInt(cfg.SYSBG_UCLAMP_MAX, 10, 100, 60);
    c.BOOST_UCLAMP = clampInt(cfg.BOOST_UCLAMP, 10, 100, 40);

    const bsec = parseFloat(cfg.BOOST_SECONDS);
    c.BOOST_SECONDS = Number.isFinite(bsec) && bsec >= 0.5 && bsec <= 5 ? String(bsec) : "1.5";

    const f2fs = String(cfg.F2FS_CP_INTERVAL ?? "").trim();
    c.F2FS_CP_INTERVAL = /^\d+$/.test(f2fs) ? String(Math.min(600, parseInt(f2fs, 10))) : "";

    for (const [k, re] of Object.entries(ALLOWED_SELECT)) {
      const val = String(cfg[k] ?? "").trim();
      c[k] = re.test(val) ? val : DEFAULTS[k];
    }
    return c;
  }

  function buildConfigFile(cfg) {
    const c = sanitizeConfig(cfg);
    return `# Munch 6.18 Tweaks configuration
# Managed by WebUI or edit manually. 1 = enabled, 0 = disabled.

# Bootloader locked property spoof (does not actually lock the bootloader)
HIDE_BL=${c.HIDE_BL}

# True bypass charging / 80% charge limit (uses kernel battery/bypass_charging)
CHARGE_LIMIT=${c.CHARGE_LIMIT}
CUT_AT=${c.CUT_AT}
RESUME_AT=${c.RESUME_AT}
BYPASS_MANUAL=${c.BYPASS_MANUAL}

# Network tuning (BBR + FQ are built into the 6.18 kernel)
NET=${c.NET}
TCP_CC=${c.TCP_CC}
DEFAULT_QDISC=${c.DEFAULT_QDISC}
TCP_FASTOPEN=${c.TCP_FASTOPEN}
NETDEV_BACKLOG=${c.NETDEV_BACKLOG}
SOMAXCONN=${c.SOMAXCONN}
SYN_BACKLOG=${c.SYN_BACKLOG}
FIN_TIMEOUT=${c.FIN_TIMEOUT}

# Virtual memory & MGLRU
VM=${c.VM}
SWAPPINESS=${c.SWAPPINESS}
MGLRU_MIN_TTL=${c.MGLRU_MIN_TTL}

# ZRAM
ZRAM=${c.ZRAM}
ZRAM_ALGO=${c.ZRAM_ALGO}
ZRAM_PERCENT=${c.ZRAM_PERCENT}

# I/O tuning (UFS 3.1)
IO=${c.IO}
IO_SCHED=${c.IO_SCHED}
READ_AHEAD=${c.READ_AHEAD}
F2FS_CP_INTERVAL=${c.F2FS_CP_INTERVAL}

# CPU tuning
CPU=${c.CPU}
RATE_LIMIT_US=${c.RATE_LIMIT_US}
BG_UCLAMP_MAX=${c.BG_UCLAMP_MAX}
SYSBG_UCLAMP_MAX=${c.SYSBG_UCLAMP_MAX}

# Optional touch boost daemon (0 recommended: HyperOS already boosts on touch)
TOUCHBOOST=${c.TOUCHBOOST}
BOOST_UCLAMP=${c.BOOST_UCLAMP}
BOOST_SECONDS=${c.BOOST_SECONDS}

# Disable runtime debug/stats overhead
DEBUG_OFF=${c.DEBUG_OFF}
`;
  }

  function updateSliderLabels() {
    setText("val-CUT_AT", `${draftCfg.CUT_AT}%`);
    setText("val-RESUME_AT", `${draftCfg.RESUME_AT}%`);
    setText("val-SWAPPINESS", draftCfg.SWAPPINESS);
    setText("val-ZRAM_PERCENT", `${draftCfg.ZRAM_PERCENT}%`);
    setText("val-BG_UCLAMP_MAX", draftCfg.BG_UCLAMP_MAX);
    setText("val-SYSBG_UCLAMP_MAX", draftCfg.SYSBG_UCLAMP_MAX);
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
    updateDirtyBar();
  }

  function isDirty() {
    const a = sanitizeConfig(savedCfg);
    const b = sanitizeConfig(draftCfg);
    return Object.keys(DEFAULTS).some((k) => a[k] !== b[k]);
  }

  function updateDirtyBar() {
    const bar = document.getElementById("save-bar");
    bar.classList.toggle("hidden", !isDirty());
  }

  function populateTcpOptions(availStr) {
    const sel = document.getElementById("sel-TCP_CC");
    if (!sel || !availStr) return;
    const algos = availStr.trim().split(/\s+/).filter((a) => /^[a-z0-9_-]+$/i.test(a));
    if (!algos.length) return;
    const current = draftCfg.TCP_CC;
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
      if (eq > 0) kv[line.slice(0, eq)] = line.slice(eq + 1);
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
    setText("st-bypass-sub", hasNode ? `Limit ${draftCfg.CHARGE_LIMIT === "1" ? `${draftCfg.CUT_AT}%/${draftCfg.RESUME_AT}%` : "off"}` : `input_suspend=${kv.INPUT_SUSPEND || "--"}`);
    setText("bypass-chip", bypassOn ? "ON" : "OFF", bypassOn ? "chip-ok" : "chip-muted");

    const blGreen = kv.BL_STATE === "green" && kv.BL_LOCKED === "1" && kv.BL_VBMETA === "locked";
    setText("st-bl", blGreen ? "LOCKED" : (kv.BL_STATE || "--").toUpperCase(), blGreen ? "ok" : "warn");
    setText("st-bl-sub", `oem_unlock=${kv.OEM_ALLOWED || "--"}`);

    setText("p-bl-state", kv.BL_STATE || "--");
    setText("p-bl-locked", kv.BL_LOCKED || "--");
    setText("p-bl-vbmeta", kv.BL_VBMETA || "--");
    setText("p-bl-verity", kv.BL_VERITY || "--");

    setText("lv-net", `${kv.TCP_CC || "--"} / ${kv.QDISC || "--"}`);
    setText("lv-tfo", kv.FASTOPEN || "--");
    setText("lv-swap", kv.SWAPPINESS || "--");
    setText("lv-mglru", `${kv.MGLRU || "--"} / ${kv.MGLRU_TTL || "--"} ms`);
    setText("lv-zram", activeBracket(kv.ZRAM_ALGO));
    setText("lv-io", `${activeBracket(kv.IO_SCHED)} / ${kv.READ_AHEAD || "--"} KB`);
    setText("lv-rate", kv.RATE_LIMIT ? `${kv.RATE_LIMIT} µs` : "--");
    setText("lv-uclamp", `${kv.BG_UCLAMP || "--"} / ${kv.SYSBG_UCLAMP || "--"}`);
    setText("lv-usb", `present=${kv.USB_PRESENT || "--"} fast=${kv.USB_FAST || "--"} pd=${kv.USB_PD || "--"}`);
    setText("lv-flag", kv.MANUAL_FLAG || "unset");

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
      setText("st-bypass-sub", hasNode ? `Limit ${savedCfg.CHARGE_LIMIT === "1" ? `${savedCfg.CUT_AT}%/${savedCfg.RESUME_AT}%` : "off"}` : `input_suspend=${kv.INPUT_SUSPEND || "--"}`);
    }
    populateTcpOptions(kv.TCP_AVAIL);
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

    const cmd = `
MODDIR=${MODDIR}
b=/sys/class/power_supply/battery
u=/sys/class/power_supply/usb
r() { cat "$1" 2>/dev/null || echo ""; }
printf 'UNAME=%s\\n' "$(uname -r)"
printf 'BAT_CAP=%s\\n' "$(r $b/capacity)"
printf 'BAT_STATUS=%s\\n' "$(r $b/status)"
printf 'BAT_TEMP=%s\\n' "$(r $b/temp)"
printf 'BAT_VOLT=%s\\n' "$(r $b/voltage_now)"
printf 'BAT_CURR=%s\\n' "$(r $b/current_now)"
printf 'USB_PRESENT=%s\\n' "$(r $u/present)"
printf 'USB_FAST=%s\\n' "$(r $u/fastcharge_mode)"
printf 'USB_PD=%s\\n' "$(r $u/pd_authentication)"
printf 'USB_PWR=%s\\n' "$(r $u/power_max)"
[ -e $b/bypass_charging ] && printf 'BYPASS_NODE=1\\n' || printf 'BYPASS_NODE=0\\n'
printf 'BYPASS_VAL=%s\\n' "$(r $b/bypass_charging)"
printf 'INPUT_SUSPEND=%s\\n' "$(r $b/input_suspend)"
[ -f "$MODDIR/bypass.flag" ] && printf 'MANUAL_FLAG=%s\\n' "$(r "$MODDIR/bypass.flag")" || printf 'MANUAL_FLAG=unset\\n'
printf 'TCP_CC=%s\\n' "$(r /proc/sys/net/ipv4/tcp_congestion_control)"
printf 'TCP_AVAIL=%s\\n' "$(r /proc/sys/net/ipv4/tcp_available_congestion_control)"
printf 'QDISC=%s\\n' "$(r /proc/sys/net/core/default_qdisc)"
printf 'FASTOPEN=%s\\n' "$(r /proc/sys/net/ipv4/tcp_fastopen)"
printf 'SWAPPINESS=%s\\n' "$(r /proc/sys/vm/swappiness)"
printf 'MGLRU=%s\\n' "$(r /sys/kernel/mm/lru_gen/enabled)"
printf 'MGLRU_TTL=%s\\n' "$(r /sys/kernel/mm/lru_gen/min_ttl_ms)"
printf 'ZRAM_ALGO=%s\\n' "$(r /sys/block/zram0/comp_algorithm)"
printf 'IO_SCHED=%s\\n' "$(r /sys/block/sda/queue/scheduler)"
printf 'READ_AHEAD=%s\\n' "$(r /sys/block/sda/queue/read_ahead_kb)"
printf 'RATE_LIMIT=%s\\n' "$(r /sys/devices/system/cpu/cpufreq/policy0/schedutil/rate_limit_us)"
printf 'BG_UCLAMP=%s\\n' "$(r /dev/cpuctl/background/cpu.uclamp.max)"
printf 'SYSBG_UCLAMP=%s\\n' "$(r /dev/cpuctl/system-background/cpu.uclamp.max)"
printf 'BL_STATE=%s\\n' "$(getprop ro.boot.verifiedbootstate)"
printf 'BL_LOCKED=%s\\n' "$(getprop ro.boot.flash.locked)"
printf 'BL_VBMETA=%s\\n' "$(getprop ro.boot.vbmeta.device_state)"
printf 'BL_VERITY=%s\\n' "$(getprop ro.boot.veritymode)"
printf 'OEM_ALLOWED=%s\\n' "$(getprop sys.oem_unlock_allowed)"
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

    const writeCmd = `cat <<'MUNCH_CFG_EOF' > ${CONFIG_PATH}.tmp
${content}MUNCH_CFG_EOF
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
        showToast("Saved & applied live (ZRAM/BL spoof need reboot)", "ok");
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
        updateDirtyBar();
      });
    });

    document.getElementById("btn-refresh").addEventListener("click", refresh);
    document.getElementById("btn-bypass-on").addEventListener("click", () => toggleBypass(true));
    document.getElementById("btn-bypass-off").addEventListener("click", () => toggleBypass(false));
    document.getElementById("btn-save").addEventListener("click", () => saveConfig(false));
    document.getElementById("btn-save-apply").addEventListener("click", () => saveConfig(true));
    document.getElementById("btn-reset").addEventListener("click", () => {
      draftCfg = { ...DEFAULTS };
      populateForm(draftCfg);
      showToast("Defaults loaded — tap Save & Apply to confirm");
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
