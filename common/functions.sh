#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# HyperCool - shared functions (sourced by post-fs-data.sh / service.sh)
# shellcheck disable=SC2034

export PATH=/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin:/data/adb/magisk:"$PATH"
# Root/early-boot shells often default to another zone (or UTC); use Android's own zone for timestamps.
_hc_tz=$(getprop persist.sys.timezone 2>/dev/null)
[ -n "$_hc_tz" ] && export TZ="$_hc_tz"
HC_DATA=/data/adb/hypercool
HC_CFG=$HC_DATA/config.conf
HC_BOOTCFG=$HC_DATA/boot_config.conf
HC_STATUS=$HC_DATA/status.conf
HC_PFD_STATUS=$HC_DATA/status_pfd.conf
HC_LOG=$HC_DATA/boot.log
HC_BAKDIR=$HC_DATA/backup
HC_ROMBAK=$HC_BAKDIR/rom.bak
HC_OK=0
HC_FAIL=0

# restore_feature() comes from the standalone restorer
HC_LIB_ONLY=1
# shellcheck source=/dev/null
. "${MODDIR:-${0%/*}}/common/restore.sh"

# ================================================================ helpers
log() { echo "[$(date '+%H:%M:%S')] $*" >> "$HC_LOG"; }

# cfg <key> <default>  -> value from config (never sourced, safe parse)
cfg() {
  _v=$(sed -n "s/^$1=//p" "$HC_CFG" 2>/dev/null | tail -n 1 | tr -d '\r')
  if [ -n "$_v" ]; then echo "$_v"; else echo "$2"; fi
}
on() { [ "$(cfg "$1" 0)" = "1" ]; }
# num <key> <default> -> integer value or default
num() {
  _n=$(cfg "$1" "$2")
  case "$_n" in ''|*[!0-9]*) echo "$2" ;; *) echo "$_n" ;; esac
}
# rng <key> <default> <min> <max> -> integer clamped to range (0 is kept as "off")
rng() {
  _r=$(num "$1" "$2")
  [ "$_r" = 0 ] && { echo 0; return; }
  [ "$_r" -lt "$3" ] && _r=$3
  [ "$_r" -gt "$4" ] && _r=$4
  echo "$_r"
}
rd() { cat "$1" 2>/dev/null; }

# st <key> <state> [detail] ; state: applied|partial|skipped|failed|off
st() {
  echo "$1=$2|$3" >> "${HC_STATUS_OUT:-$HC_STATUS}"
  log "$1 -> $2${3:+ ($3)}"
}

cnt_reset() { HC_OK=0; HC_FAIL=0; HC_RO=0; }
HC_RO=0
# wtry <node> <value> : 0 = value is in place, 1 = rejected, 2 = node read-only, 3 = missing
wtry() {
  [ -e "$1" ] || return 3
  _cv=$(tr -s ' \t\n' '   ' < "$1" 2>/dev/null | sed 's/ *$//')
  _nv=$(echo "$2" | tr -s ' \t' '  ')
  [ -n "$_cv" ] && [ "$_cv" = "$_nv" ] && return 0
  { echo "$2" > "$1"; } 2>/dev/null && return 0
  _m=$(stat -c %a "$1" 2>/dev/null)
  case "$_m" in
    [2367]??|?[2367]??) ;;
    *)
      # owner has no write bit: some nodes still accept writes after chmod
      chmod u+w "$1" 2>/dev/null
      if { echo "$2" > "$1"; } 2>/dev/null; then chmod "$_m" "$1" 2>/dev/null; return 0; fi
      [ -n "$_m" ] && chmod "$_m" "$1" 2>/dev/null
      return 2 ;;
  esac
  return 1
}
# wn <node> <value> : write and count (ok / failed / read-only)
wn() {
  wtry "$1" "$2"
  case $? in
    0) HC_OK=$((HC_OK + 1)); return 0 ;;
    1) HC_FAIL=$((HC_FAIL + 1)); log "  rejected: $1 <- $2" ;;
    2) HC_RO=$((HC_RO + 1)); log "  read-only: $1" ;;
  esac
  return 1
}

# fin <key> [detail] [skip-detail]: counters -> status line
fin() {
  _ro=""
  [ "${HC_RO:-0}" -gt 0 ] && _ro="$HC_RO read-only node(s) left stock"
  if [ "$HC_OK" -gt 0 ] && [ "$HC_FAIL" -eq 0 ]; then st "$1" applied "$2${_ro:+; $_ro}"
  elif [ "$HC_OK" -gt 0 ]; then st "$1" partial "$HC_OK ok / $HC_FAIL rejected${_ro:+ / $_ro}${2:+; $2}"
  elif [ "$HC_FAIL" -gt 0 ]; then st "$1" failed "$HC_FAIL writes rejected${_ro:+, $_ro}; see boot.log"
  elif [ "${HC_RO:-0}" -gt 0 ]; then st "$1" skipped "read-only on this kernel ($HC_RO node(s))"
  else st "$1" skipped "${3:-not supported by this kernel/ROM}"
  fi
}
cnt_ok() { HC_OK=$((HC_OK + 1)); }
cnt_fail() { HC_FAIL=$((HC_FAIL + 1)); }

# ================================================================ runtime props
# Runtime only (resetprop -n): never written to persistent storage.
HC_DEBUG_PROPS="persist.vendor.ssr.enable_ramdumps=0 persist.sys.offlinelog.kernel=false persist.sys.offlinelog.logcat=false persist.sys.offlinelog.logcatkernel=false debug.atrace.tags.enableflags=0 persist.traced.enable=0 persist.ims.disableDebugLogs=1 persist.ims.disableQXDMLogs=1 persist.ims.disableIMSLogs=1 persist.ims.enableADBLogs=0 persist.data.qmi.adb_logmask=0 persist.debug.wfd.enable=0 persist.android.strictmode=0 profiler.force_disable_err_rpt=1 profiler.force_disable_ulog=1 libc.debug.malloc=0 vidc.debug.level=0 debug.egl.profiler=0 debug.hwui.skia_tracing_enabled=false debug.hwui.skia_use_perfetto_track_events=false persist.vendor.ims.debug=0 persist.vendor.ims.loglevel=0 persist.vendor.btstack.enable.snooplog=0 persist.radio.adb_log_on=0 persist.vendor.radio.adb_log_on=0"
HC_BLUR_PROPS="ro.miui.has_real_blur=0 ro.miui.has_blur=0 ro.miui.backdrop_sampling_enabled=0 persist.sys.background_blur_supported=false persist.sysui.miui_blur_enabled=0 ro.surface_flinger.supports_background_blur=0 ro.sf.blurs_are_expensive=1 disableBlurs=1 enable_blurs_on_windows=0"

# hc_props <list> [persist-only] -> number of props set
hc_props() {
  _pc=0
  for _pv in $1; do
    if [ "$2" = persist ]; then case "$_pv" in persist.*) ;; *) continue ;; esac; fi
    resetprop -n "${_pv%%=*}" "${_pv#*=}" 2>/dev/null && _pc=$((_pc + 1))
  done
  echo "$_pc"
}

# Stop app preloading: Xiaomi HyperOS / MIUI props, each one is read by miui-services.jar or miui-framework.jar
HC_PRELOAD_PROPS="persist.sys.prestart.proc=false persist.sys.prestart.feedback.enable=false persist.sys.preload.enable=false persist.sys.precache.enable=false persist.sys.smartcache.enable=false persist.sys.app_dexfile_preload.enable=false persist.sys.art_startup_class_preload.enable=false persist.sys.spc.proc_restart_enable=false"
hc_preload_rom() { [ -f /system_ext/framework/miui-services.jar ] || [ -f /system_ext/framework/miui-framework.jar ]; }

# ================================================================ CPU topology
hc_policy_by_max() { # $1 = min|max
  _best=""
  if [ "$1" = min ]; then _bm=999999999; else _bm=0; fi
  for _p in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$_p" ] || continue
    _m=$(rd "$_p/cpuinfo_max_freq"); [ -n "$_m" ] || continue
    if [ "$1" = min ] && [ "$_m" -lt "$_bm" ]; then _bm=$_m; _best=$_p; fi
    if [ "$1" = max ] && [ "$_m" -gt "$_bm" ]; then _bm=$_m; _best=$_p; fi
  done
  echo "$_best"
}
hc_little_policy() { hc_policy_by_max min; }

# ================================================================ HEAT (kernel)

# CPU keeper (common/cpu_watch.sh): what it must put back when the ROM undoes a cap or the prime parking
hc_keep() { echo "$1|$2|$3|$4" >> "${HC_KEEP_LIST:-$HC_DATA/cpu_keep.list}"; }
hc_keep_reset() { : > "${HC_KEEP_LIST:-$HC_DATA/cpu_keep.list}"; }
f_cpu_keeper() {
  [ -s "${HC_KEEP_LIST:-$HC_DATA/cpu_keep.list}" ] || return 0
  nohup nice -n 19 sh "$MODDIR/common/cpu_watch.sh" >/dev/null 2>&1 &
  log "cpu keeper started (caps / prime parking are put back when the ROM undoes them)"
}
f_cpu_cap() {
  _pct=$(num cpu_cap 0)
  # v1.0 used levels 1/2/3
  case "$_pct" in 1) _pct=95 ;; 2) _pct=88 ;; 3) _pct=80 ;; esac
  [ "$_pct" = 0 ] && { st cpu_cap off; return; }
  [ "$_pct" -lt 40 ] && _pct=40
  [ "$_pct" -ge 100 ] && { st cpu_cap off "100% = no cap"; return; }
  cnt_reset
  _little=$(hc_little_policy)
  _np=0
  for _p in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$_p" ] && _np=$((_np + 1))
  done
  _det=""; _lk=0; _ci=-1
  _lock=$(cfg cpu_cap_lock 1)
  # MediaTek: the PPM user limit is honoured by the MTK power/perf stack
  _ppm=/proc/ppm/policy/hard_userlimit_max_cpu_freq
  for _p in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$_p" ] || continue
    _ci=$((_ci + 1))
    # a single-policy kernel has no separate little cluster to skip
    [ "$_np" -gt 1 ] && [ "$_p" = "$_little" ] && continue
    _max=$(rd "$_p/cpuinfo_max_freq"); [ -n "$_max" ] || continue
    _tgt=$((_max * _pct / 100))
    _sel=0
    for _f in $(rd "$_p/scaling_available_frequencies"); do
      if [ "$_f" -le "$_tgt" ] && [ "$_f" -gt "$_sel" ]; then _sel=$_f; fi
    done
    [ "$_sel" = 0 ] && _sel=$_tgt
    if on_mtk_ok && [ -e "$_ppm" ] && { echo "$_ci $_sel" > "$_ppm"; } 2>/dev/null; then
      cnt_ok; _ppmok=1
    fi
    if wn "$_p/scaling_max_freq" "$_sel"; then
      _det="$_det ${_p##*/}=$((_sel / 1000))MHz"
      hc_keep node "$_p/scaling_max_freq" "$_sel" "$_lock"
      # lock: non-root ROM services (perf HAL, boosters) can no longer raise it
      [ "$_lock" = 1 ] && chmod 0444 "$_p/scaling_max_freq" 2>/dev/null && _lk=$((_lk + 1))
    fi
  done
  if [ "${_ppmok:-0}" = 1 ]; then
    _det="$_det, MediaTek PPM"
    [ "$_lock" = 1 ] && chmod 0444 "$_ppm" 2>/dev/null
  fi
  _ppmok=0
  [ "$_lk" -gt 0 ] && _det="$_det, locked"
  if [ -n "$_det" ]; then fin cpu_cap "${_pct}% cap:$_det"; else fin cpu_cap; fi
}

# little-core cap: same idea as f_cpu_cap, for the smallest cluster only (UI and background work run there)
f_cpu_cap_little() {
  _pct=$(num cpu_cap_little 0)
  [ "$_pct" = 0 ] && { st cpu_cap_little off; return; }
  [ "$_pct" -lt 50 ] && _pct=50
  [ "$_pct" -ge 100 ] && { st cpu_cap_little off "100% = no cap"; return; }
  _little=$(hc_little_policy)
  _np=0
  for _p in /sys/devices/system/cpu/cpufreq/policy*; do [ -d "$_p" ] && _np=$((_np + 1)); done
  if [ -z "$_little" ] || [ ! -d "$_little" ] || [ "$_np" -lt 2 ]; then
    st cpu_cap_little skipped "needs a separate little cluster"; return
  fi
  cnt_reset
  _lock=$(cfg cpu_cap_little_lock 1)
  _ppm=/proc/ppm/policy/hard_userlimit_max_cpu_freq
  _ci=-1; _det=""
  for _p in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$_p" ] || continue
    _ci=$((_ci + 1))
    [ "$_p" = "$_little" ] || continue
    _max=$(rd "$_p/cpuinfo_max_freq"); [ -n "$_max" ] || break
    _tgt=$((_max * _pct / 100))
    _sel=0
    for _f in $(rd "$_p/scaling_available_frequencies"); do
      if [ "$_f" -le "$_tgt" ] && [ "$_f" -gt "$_sel" ]; then _sel=$_f; fi
    done
    [ "$_sel" = 0 ] && _sel=$_tgt
    if on_mtk_ok && [ -e "$_ppm" ] && { echo "$_ci $_sel" > "$_ppm"; } 2>/dev/null; then
      cnt_ok; _det="$_det MediaTek PPM,"
    fi
    if wn "$_p/scaling_max_freq" "$_sel"; then
      _det="$_det ${_p##*/}=$((_sel / 1000))MHz"
      hc_keep node "$_p/scaling_max_freq" "$_sel" "$_lock"
      [ "$_lock" = 1 ] && chmod 0444 "$_p/scaling_max_freq" 2>/dev/null && _det="$_det, locked"
    fi
    break
  done
  if [ -n "$_det" ]; then fin cpu_cap_little "${_pct}% cap:$_det"; else fin cpu_cap_little; fi
}

# hc_in_cpulist <cpu> <list like "0,6-7">
hc_in_cpulist() {
  for _it in $(echo "$2" | tr ',' ' '); do
    case "$_it" in
      *-*) _a=${_it%-*}; _b=${_it#*-}
           [ "$1" -ge "$_a" ] 2>/dev/null && [ "$1" -le "$_b" ] 2>/dev/null && return 0 ;;
      *) [ "$_it" = "$1" ] && return 0 ;;
    esac
  done
  return 1
}
# hc_core_state <cpu> <core_ctl dir>: prints 1/0 from the cpu's "Paused:" (or "Isolated:") line in global_state, nothing if absent
hc_core_state() {
  [ -f "$2/global_state" ] || return 0
  awk -v c="CPU$1" '$1==c{f=1;next} /^CPU[0-9]+$/{f=0} f && ($1=="Paused:" || $1=="Isolated:"){print $2; exit}' "$2/global_state" 2>/dev/null
}
# hc_pp_back <core_ctl dir> <min_cpus> <max_cpus>: limits back to what they were before parking
hc_pp_back() {
  case "$2" in ''|*[!0-9]*) ;; *) wtry "$1/min_cpus" "$2" ;; esac
  case "$3" in ''|*[!0-9]*) ;; *) wtry "$1/max_cpus" "$3" ;; esac
}
f_prime_park() {
  on prime_park || { st prime_park off; return; }
  on_qcom_ok || { st prime_park skipped "needs Qualcomm core_ctl (not on MediaTek)"; return; }
  cnt_reset
  _pp=$(hc_policy_by_max max)
  _lp=$(hc_little_policy)
  if [ -n "$_pp" ] && [ "$_pp" != "$_lp" ]; then
    _c=$(rd "$_pp/related_cpus" | awk '{print $1}')
    _cc=/sys/devices/system/cpu/cpu$_c/core_ctl
    _en=""
    # limits before any write: put back when parking does not work
    _omin=$(rd "$_cc/min_cpus"); _omax=$(rd "$_cc/max_cpus")
    if [ -f "$_cc/enable" ] && [ "$(rd "$_cc/enable")" = 0 ]; then
      # core_ctl is off on this cluster: limits first, then switch it on (reverted below if it does not work)
      if [ ! -f "$_cc/max_cpus" ]; then
        fin prime_park "" "core_ctl is disabled on this cluster (enable=0) and has no max_cpus"
        return
      fi
      [ -f "$_cc/min_cpus" ] && wtry "$_cc/min_cpus" 0
      wtry "$_cc/max_cpus" 0
      if ! wtry "$_cc/enable" 1; then
        hc_pp_back "$_cc" "$_omin" "$_omax"
        fin prime_park "" "core_ctl is disabled on this cluster (enable=0) and does not accept enable=1"
        return
      fi
      _en=1
    fi
    if [ -f "$_cc/max_cpus" ]; then
      [ -f "$_cc/min_cpus" ] && wn "$_cc/min_cpus" 0
      wn "$_cc/max_cpus" 0
      # check that the core is really parked before saying so
      _why=""
      if [ -f "$_cc/enable" ] && [ "$(rd "$_cc/enable")" != 1 ]; then _why="core_ctl is off on this cluster (enable=0)"; fi
      if [ -z "$_why" ] && [ "$(rd "$_cc/max_cpus")" != 0 ]; then _why="the kernel did not keep max_cpus=0"; fi
      if [ -z "$_why" ]; then
        # core_ctl pauses/isolates the core a moment later: wait up to 6 s.
        # Source: the cpu's Paused/Isolated line in global_state, else the isolated mask, else nothing to check (trust the read-back)
        _ok=""; _t=0
        while [ "$_t" -lt 6 ]; do
          sleep 1
          _pz=$(hc_core_state "$_c" "$_cc")
          if [ "$_pz" = 1 ]; then _ok=1; break; fi
          if [ -z "$_pz" ]; then
            if [ -e /sys/devices/system/cpu/isolated ]; then
              hc_in_cpulist "$_c" "$(rd /sys/devices/system/cpu/isolated)" && { _ok=1; break; }
            else
              _ok=1; break
            fi
          fi
          _t=$((_t + 1))
        done
        [ -n "$_ok" ] || _why="cpu$_c was not parked (paused/isolated) by core_ctl"
      fi
      if [ -n "$_why" ]; then
        hc_pp_back "$_cc" "$_omin" "$_omax"
        [ -n "$_en" ] && wtry "$_cc/enable" 0
        log "  prime_park: $_why${_en:+, core_ctl switched off again}"
        st prime_park skipped "$_why${_en:+ (core_ctl put back to off)}"
        return
      fi
      # keep the ROM from writing the nodes again (only helps against non-root writers)
      for _n in enable min_cpus max_cpus; do [ -f "$_cc/$_n" ] && chmod 0444 "$_cc/$_n" 2>/dev/null; done
      _lk=", locked"
      hc_keep park "$_c" "$_cc"
      # the parked cluster idles at the lowest frequency of its policy (kHz -> MHz, differs per device)
      _mf=$(rd "$_pp/scaling_min_freq")
      case "$_mf" in ''|*[!0-9]*) _mf=$(rd "$_pp/cpuinfo_min_freq") ;; esac
      case "$_mf" in ''|*[!0-9]*) _mf="" ;; *) _mf=" $((_mf / 1000)) MHz" ;; esac
      _tx="cluster of cpu$_c parked (paused via core_ctl, stays online at minimum frequency$_mf"
      [ -n "$_en" ] && _tx="$_tx, core_ctl switched on by HyperCool, stock again after a reboot"
      fin prime_park "$_tx$_lk)"
      return
    fi
  fi
  fin prime_park "" "no core_ctl for the prime cluster"
}

# GPU frequency cap
hc_gpu_table() { # sets _gk (Adreno dir) or _gd (devfreq dir) and _fl (Hz, highest first)
  _gk=""; _gd=""; _fl=""
  if [ -d /sys/class/kgsl/kgsl-3d0 ] && on_qcom_ok; then
    _gk=/sys/class/kgsl/kgsl-3d0
    _fl=$(rd "$_gk/gpu_available_frequencies"; rd "$_gk/devfreq/available_frequencies")
  elif on_mtk_ok && _gd=$(hc_gpu_dev); then
    _fl=$(rd "$_gd/available_frequencies")
  else
    return 1
  fi
  _fl=$(echo "$_fl" | tr ' ' '\n' | grep -E '^[1-9][0-9]*$' | sort -rnu)
  [ "$(echo "$_fl" | grep -c .)" -ge 2 ]
}
f_gpu_cap() {
  _gv=$(num gpu_cap 0)
  [ "$_gv" = 0 ] && { st gpu_cap off; return; }
  cnt_reset
  hc_gpu_table || { fin gpu_cap "" "no readable Adreno kgsl or devfreq GPU frequency table (MediaTek GED-only kernels are not supported)"; return; }
  _nf=$(echo "$_fl" | grep -c .)
  _half=$((_nf / 2)); [ "$_half" -lt 1 ] && _half=1
  if [ "$_gv" -le 4 ]; then
    _idx=$_gv
  else
    _idx=$((_nf - 1)); _i=0
    for _f in $_fl; do
      [ "$_f" -le $((_gv * 1000000)) ] && { _idx=$_i; break; }
      _i=$((_i + 1))
    done
  fi
  _cut=""; [ "$_idx" -gt "$_half" ] && { _idx=$_half; _cut=" (kept in the upper half of the GPU table for safety)"; }
  _fq=$(echo "$_fl" | sed -n "$((_idx + 1))p")
  [ "$_idx" = 0 ] && { st gpu_cap applied "$((_fq / 1000000)) MHz is the GPU maximum: nothing to cap"; return; }
  _lock=$(cfg gpu_cap_lock 1)
  _how=""; _node=""
  if [ -n "$_gk" ]; then
    _np=$(rd "$_gk/num_pwrlevels")
    # max_pwrlevel indexes the same table only when it has one entry per power level
    if [ "$_np" = "$_nf" ] || [ "$_np" = "$((_nf + 1))" ]; then
      wtry "$_gk/max_pwrlevel" "$_idx" && { _how=max_pwrlevel; _node=$_gk/max_pwrlevel; }
    fi
    [ -z "$_how" ] && wtry "$_gk/devfreq/max_freq" "$_fq" && { _how=devfreq/max_freq; _node=$_gk/devfreq/max_freq; }
    [ -z "$_how" ] && wtry "$_gk/max_gpuclk" "$_fq" && { _how=max_gpuclk; _node=$_gk/max_gpuclk; }
  else
    wtry "$_gd/max_freq" "$_fq" && { _how="devfreq ${_gd##*/}"; _node=$_gd/max_freq; }
  fi
  if [ -z "$_how" ]; then
    cnt_fail; log "  gpu_cap: every GPU limit node rejected $_fq"
    fin gpu_cap
    return
  fi
  cnt_ok
  _lk=""
  [ "$_lock" = 1 ] && chmod 0444 "$_node" 2>/dev/null && _lk=", locked"
  fin gpu_cap "max $((_fq / 1000000)) MHz via $_how$_cut$_lk"
}

# bus_cap (Qualcomm) - memory bus ceiling: DDR and LLCC at the step nearest bus_cap % of their highest
# one (never the lowest step). GKI kernels: bus_dcvs/<DDR|LLCC>/hw_max_freq; older ones: the max_freq of the CPU-DDR /
# LLCC bandwidth and latency devfreq voters. GPU, L3 and storage are left alone. Applied once at boot
# (after Balanced system defaults, which opens the full range); the kernel puts the stock value back on
# reboot. Lock (bus_cap_lock) makes the nodes read-only so the ROM cannot raise them again.
hc_step_below() { # <available frequencies file> <percent>: "<top> <step nearest that share>"
  _sl=$(tr ' ' '\n' < "$1" 2>/dev/null | grep -E '^[0-9]+$' | sort -un)
  _sn=$(echo "$_sl" | grep -c .); [ "$_sn" -ge 3 ] || return 1
  _sh=$(echo "$_sl" | tail -n 1); _slo=$(echo "$_sl" | head -n 1)
  _st=$((_sh / 100 * $2)); _sb=""; _sd=""
  for _sv in $_sl; do
    # never the lowest step: the bus must still be able to speed up
    [ "$_sv" = "$_slo" ] && continue
    _dd=$((_sv - _st)); [ "$_dd" -lt 0 ] && _dd=$((-_dd))
    if [ -z "$_sd" ] || [ "$_dd" -lt "$_sd" ]; then _sd=$_dd; _sb=$_sv; fi
  done
  [ -n "$_sb" ] || return 1
  echo "$_sh $_sb"
}
f_bus_cap() {
  _bc=$(num bus_cap 0); case "$_bc" in 0) st bus_cap off; return ;; 1) _bc=90 ;; 2) _bc=75 ;; 3) _bc=60 ;; esac
  [ "$_bc" -lt 50 ] && _bc=50; [ "$_bc" -ge 100 ] && { st bus_cap off; return; }
  on_qcom_ok || { st bus_cap skipped "Qualcomm only"; return; }
  cnt_reset
  _lock=$(cfg bus_cap_lock 1); _done=""; _lk=0
  # bus_cap_set <name> <node to write> <frequency table> [min node]
  bus_cap_set() {
    _hb=$(hc_step_below "$3" "$_bc") || return 1
    _hi=${_hb% *}; _to=${_hb#* }
    [ "$_to" -lt "$_hi" ] || return 1
    if [ -n "$4" ] && [ -e "$4" ]; then
      _mn=$(rd "$4"); case "$_mn" in ''|*[!0-9]*) _mn=0 ;; esac
      # a floor above the new ceiling would be refused: leave such a voter as it is
      [ "$_mn" -gt "$_to" ] && { log "  bus_cap: $1 floor $_mn above $_to, left alone"; return 1; }
    fi
    wn "$2" "$_to" || return 1
    [ "$_lock" = 1 ] && chmod 0444 "$2" 2>/dev/null && _lk=$((_lk + 1))
    _done="$_done${_done:+, }$1 $(( _to * 100 / _hi ))%"
  }
  # bus_cap_voters <name> <bus_dcvs dir>: when the kernel refuses hw_max_freq, lower max_freq of the memlat / bwmon
  # voters of that block to the same step (they only limit what the CPUs ask for; the block's own ceiling stays)
  bus_cap_voters() {
    _hb=$(hc_step_below "$2/available_frequencies" "$_bc") || return 1
    _hi=${_hb% *}; _to=${_hb#* }; _vn=0
    for _v in "$2"/*; do
      [ -f "$_v/max_freq" ] && [ -f "$_v/min_freq" ] || continue
      case "${_v##*/}" in *memlat*|*bwmon*) ;; *) continue ;; esac
      _vm=$(rd "$_v/max_freq"); case "$_vm" in ''|*[!0-9]*) continue ;; esac
      [ "$_to" -lt "$_vm" ] || continue
      _mn=$(rd "$_v/min_freq"); case "$_mn" in ''|*[!0-9]*) _mn=0 ;; esac
      [ "$_mn" -gt "$_to" ] && { log "  bus_cap: ${_v##*/} floor $_mn above $_to, left alone"; continue; }
      wn "$_v/max_freq" "$_to" || continue
      [ "$_lock" = 1 ] && chmod 0444 "$_v/max_freq" 2>/dev/null && _lk=$((_lk + 1))
      _vn=$((_vn + 1))
    done
    [ "$_vn" -gt 0 ] && _done="$_done${_done:+, }$1 voters $(( _to * 100 / _hi ))% ($_vn)"
    return 0
  }
  _gki=0; _brej=""
  for _c in DDR LLCC; do
    _p=/sys/devices/system/cpu/bus_dcvs/$_c
    [ -f "$_p/available_frequencies" ] && [ -e "$_p/hw_max_freq" ] || continue
    _gki=1
    # some kernels refuse every write here (even the value already set): use the voters of that block instead
    { echo "$(rd "$_p/hw_max_freq")" > "$_p/hw_max_freq"; } 2>/dev/null || { _brej="$_brej $_c"; continue; }
    bus_cap_set "$_c" "$_p/hw_max_freq" "$_p/available_frequencies" "$_p/hw_min_freq"
  done
  for _c in $_brej; do bus_cap_voters "$_c" "/sys/devices/system/cpu/bus_dcvs/$_c"; done
  [ -n "$_brej" ] && [ -z "$_done" ] && { st bus_cap skipped "the kernel refuses hw_max_freq and no memlat / bwmon voter could be lowered"; return; }
  if [ "$_gki" = 0 ]; then
    for _d in /sys/class/devfreq/*; do
      [ -f "$_d/available_frequencies" ] && [ -e "$_d/max_freq" ] || continue
      _dn=${_d##*/}
      case "$_dn" in *kgsl*|*gpu*|*ufs*|*mmc*|*l3*|*L3*|*npu*|*cdsp*|*venus*|*vidc*|*cam*) continue ;; esac
      case "$_dn" in *ddr*|*llcc*|*cpubw*|*cpu-bw*|*cpu*-lat*|*memlat*|*bw_hwmon*) ;; *) continue ;; esac
      bus_cap_set "$_dn" "$_d/max_freq" "$_d/available_frequencies" "$_d/min_freq"
    done
  fi
  fin bus_cap "${_done:-nothing lowered}$([ "$_lk" -gt 0 ] && echo ", locked")" "no memory bus frequency node on this kernel"
}

# GPU devfreq node for Mali / other GPUs (MediaTek, Exynos, Tensor)
hc_gpu_dev() {
  for _d in /sys/class/devfreq/*; do
    case "${_d##*/}" in *mali*|*gpu*|*GPU*) ;; *) continue ;; esac
    [ -f "$_d/available_frequencies" ] && [ -f "$_d/max_freq" ] && { echo "$_d"; return 0; }
  done
  return 1
}

f_gpu_idle() {
  on gpu_idle || { st gpu_idle off; return; }
  _k=/sys/class/kgsl/kgsl-3d0
  _t=$(rng gpu_idle_timer 64 20 200)
  cnt_reset
  if [ ! -d "$_k" ] || ! on_qcom_ok; then
    on_mtk_ok || { fin gpu_idle "" "no Adreno kgsl device"; return; }
    # Mali (MediaTek/Exynos/Tensor): demand-driven power policy, never always_on
    for _pp in /sys/class/misc/mali0/device/power_policy /sys/devices/platform/*.mali/power_policy \
               /sys/devices/platform/soc/*.mali/power_policy /sys/devices/platform/mali*/power_policy; do
      [ -f "$_pp" ] || continue
      grep -q coarse_demand "$_pp" 2>/dev/null || continue
      case "$(rd "$_pp")" in *"[coarse_demand]"*) cnt_ok ;; *) wn "$_pp" coarse_demand ;; esac
      break
    done
    fin gpu_idle "Mali power_policy coarse_demand (GPU powers down when idle)" "no Adreno kgsl or Mali power_policy"
    return
  fi
  for _n in force_clk_on force_bus_on force_rail_on force_no_nap; do wn "$_k/$_n" 0; done
  wn "$_k/bus_split" 1
  _th=$(cfg gpu_throttle 1); [ "$_th" = 0 ] || _th=1
  wn "$_k/throttling" "$_th"
  # the default (64 ms) only ever shortens the ROM timer: a ROM that already uses a shorter one keeps it.
  # A value you set yourself is always written.
  _ti=$(rd "$_k/idle_timer"); case "$_ti" in ''|*[!0-9]*) _ti=0 ;; esac
  if [ "$_t" -gt 0 ] && { [ "$_t" != 64 ] || [ "$_ti" = 0 ] || [ "$_t" -lt "$_ti" ]; }; then
    wn "$_k/idle_timer" "$_t"; _td="idle_timer ${_t}ms"
  elif [ "$_t" -gt 0 ]; then
    cnt_ok; _td="idle_timer ${_ti}ms (ROM value kept: not longer than 64 ms)"
  else
    _td="idle_timer stock"
  fi
  # after idle the GPU starts at its lowest allowed level (min_pwrlevel) and steps up from there
  _dpl=""
  _mpl=$(rd "$_k/min_pwrlevel")
  [ "$(cfg gpu_idle_low 0)" = 0 ] && _mpl=x
  case "$_mpl" in ''|*[!0-9]*) ;; *)
    [ -f "$_k/default_pwrlevel" ] && [ "$(rd "$_k/default_pwrlevel")" != "$_mpl" ] && wn "$_k/default_pwrlevel" "$_mpl" && _dpl=", starts at level $_mpl" ;;
  esac
  fin gpu_idle "$_td, GPU thermal throttling $([ "$_th" = 1 ] && echo ON || echo OFF)$_dpl"
}

f_walt_tune() {
  on walt_tune || { st walt_tune off; return; }
  _hl=$(rng walt_hispeed_load 99 50 100)
  _ur=$(rng walt_up_rate 5000 100 20000)
  cnt_reset
  _wpl=0; _whl=0; _wur=0
  for _g in /sys/devices/system/cpu/cpufreq/policy*/walt /sys/devices/system/cpu/cpufreq/policy*/schedutil \
            /sys/devices/system/cpu/cpufreq/policy*/sugov_ext; do
    [ -d "$_g" ] || continue
    case "$_g" in */walt) on_qcom_ok || continue ;; */sugov_ext) on_mtk_ok || continue ;; esac
    [ -f "$_g/pl" ] && wn "$_g/pl" 0 && _wpl=1
    [ -f "$_g/rtg_boost_freq" ] && wn "$_g/rtg_boost_freq" 0 && _wpl=1
    [ -f "$_g/hispeed_load" ] && [ "$_hl" -gt 0 ] && wn "$_g/hispeed_load" "$_hl" && _whl=1
    [ -f "$_g/up_rate_limit_us" ] && [ "$_ur" -gt 0 ] && wn "$_g/up_rate_limit_us" "$_ur" && _wur=1
  done
  if [ "$(cfg walt_sched_boost_off 1)" = "1" ] && on_qcom_ok; then
    [ -f /proc/sys/walt/sched_boost ] && wn /proc/sys/walt/sched_boost 0
    [ -f /proc/sys/walt/sched_conservative_pl ] && wn /proc/sys/walt/sched_conservative_pl 1
  fi
  # fewer small tasks boosted or grouped onto the big cores (WALT; only ever raised)
  _wut=0
  if [ "$(cfg walt_task_util 1)" = "1" ] && on_qcom_ok; then
    for _kv in sched_min_task_util_for_boost:80 sched_min_task_util_for_colocation:65; do
      for _sd in /proc/sys/walt /proc/sys/kernel; do
        _f="$_sd/${_kv%%:*}"; [ -f "$_f" ] || continue
        _cv=$(rd "$_f")
        case "$_cv" in ''|*[!0-9]*) ;; *) [ "$_cv" -lt "${_kv#*:}" ] && wn "$_f" "${_kv#*:}" && _wut=1 ;; esac
        break
      done
    done
  fi
  _wd=""
  [ "$_wpl" = 1 ] && _wd="pl off"
  [ "$_whl" = 1 ] && _wd="${_wd:+$_wd, }hispeed_load $_hl"
  [ "$_wur" = 1 ] && _wd="${_wd:+$_wd, }up_rate ${_ur}us"
  [ "$_wut" = 1 ] && _wd="${_wd:+$_wd, }task boost/colocation util 80/65"
  fin walt_tune "$_wd"
}

f_input_boost_off() {
  on input_boost_off || { st input_boost_off off; return; }
  cnt_reset
  # input_boost_mode 1 (default) = light: the boost stays but is cut to 40 ms at most and no longer pushes
  # tasks to the big cores (a shorter window is never made longer); 2 = off (the old behaviour, can lag)
  _im=$(cfg input_boost_mode 1); [ "$_im" = 2 ] || _im=1
  _b=/proc/sys/walt/input_boost
  if on_qcom_ok && [ -f "$_b/input_boost_ms" ]; then
    if [ "$_im" = 2 ]; then
      wn "$_b/input_boost_ms" 0
      if [ -f "$_b/input_boost_freq" ]; then
        _z=""; for _x in $(rd "$_b/input_boost_freq"); do _z="$_z 0"; done
        [ -n "$_z" ] && wn "$_b/input_boost_freq" "${_z# }"
      fi
    else
      ib_cap "$_b/input_boost_ms"
    fi
    [ -f "$_b/sched_boost_on_input" ] && wn "$_b/sched_boost_on_input" 0
  fi
  on_qcom_ok && for _n in /sys/module/cpu_boost/parameters/input_boost_ms \
            /sys/devices/system/cpu/cpu_boost/input_boost_ms; do
    [ -f "$_n" ] || continue
    if [ "$_im" = 2 ]; then wn "$_n" 0; else ib_cap "$_n"; fi
  done
  [ "$_im" = 2 ] && on_qcom_ok && [ -f /sys/module/cpu_boost/parameters/powerkey_input_boost_ms ] && wn /sys/module/cpu_boost/parameters/powerkey_input_boost_ms 0
  # MediaTek perfmgr touch boost (only in the off mode: there is no lighter switch)
  _tb=/proc/perfmgr/tchbst/user/usrtch
  [ "$_im" = 2 ] && on_mtk_ok && [ -f "$_tb" ] && { echo "enable 0" > "$_tb"; } 2>/dev/null && cnt_ok
  if [ "$_im" = 2 ]; then fin input_boost_off "kernel touch boost disabled"
  else fin input_boost_off "touch boost lighter: 40 ms at most, no big-core push" "no touch boost node on this kernel"; fi
}
# ib_cap <node>: touch boost time at most 40 ms; a shorter one stays
ib_cap() {
  _ibv=$(rd "$1")
  case "$_ibv" in ''|*[!0-9]*) return 0 ;; esac
  if [ "$_ibv" -gt 40 ]; then wn "$1" 40; else cnt_ok; fi
}

# bg_uval <value>: uclamp.max to write (two decimals), empty = leave stock. Uses _rel / _lc / _bc of f_bg_cpuset.
bg_uval() {
  [ "$1" -gt 0 ] && [ "$1" -lt 100 ] || return 0
  if [ "$_rel" = 1 ]; then
    [ -n "$_lc" ] || return 0
    awk -v p="$1" -v l="$_lc" -v b="$_bc" 'BEGIN { v = p * l / b; if (v < 1) v = 1; if (v >= 100) exit; printf "%.2f", v }'
  else
    echo "$1"
  fi
}
# bg_uput <node> <value>: only lowers the limit; a ROM that already set a lower one keeps it
bg_uput() {
  _cur=$(rd "$1")
  case "$_cur" in max|'') ;; *) awk -v c="$_cur" -v n="$2" 'BEGIN { exit !(c + 0 <= n + 0) }' && { cnt_ok; return 0; } ;; esac
  wn "$1" "$2"
}
f_bg_cpuset() {
  on bg_cpuset || { st bg_cpuset off; return; }
  _uc=$(rng bg_uclamp 80 10 100)
  # bg_rel=1: the limits are a share of the little cores' top speed, so the same value does the same on
  # every phone (uclamp.max itself is a share of the biggest core). 0 = the older plain uclamp.max value.
  _rel=$(cfg bg_rel 1)
  cnt_reset
  _lp=$(hc_little_policy)
  _cpus=$(rd "$_lp/related_cpus")
  _first=$(echo "$_cpus" | awk '{print $1}')
  _last=$(echo "$_cpus" | awk '{print $NF}')
  _range=""
  if [ -n "$_first" ] && [ -n "$_last" ]; then
    _range="$_first-$_last"
    for _g in background system-background restricted; do
      [ -f "/dev/cpuset/$_g/cpus" ] || continue
      # only narrow: a group already inside the little cluster (e.g. 0-1) is left as is
      _mc=$(rd "/dev/cpuset/$_g/cpus" | tr ',' '\n' | sed 's/.*-//' | sort -n | tail -n 1)
      case "$_mc" in ''|*[!0-9]*) ;; *) [ "$_mc" -le "$_last" ] && { cnt_ok; continue; } ;; esac
      wn "/dev/cpuset/$_g/cpus" "$_range"
    done
  fi
  # little-core capacity as a share of the biggest core (1024 = biggest); unknown = no relative limit
  _lc=""
  if [ "$_rel" = 1 ] && [ -n "$_first" ]; then
    _lc=$(rd "/sys/devices/system/cpu/cpu$_first/cpu_capacity")
    _bc=$(cat /sys/devices/system/cpu/cpu*/cpu_capacity 2>/dev/null | sort -n | tail -n 1)
    case "$_lc$_bc" in ''|*[!0-9]*) _lc="" ;; *) [ "$_bc" -gt 0 ] || _lc="" ;; esac
  fi
  _uc_v=$(bg_uval "$_uc")
  if [ -n "$_uc_v" ]; then
    for _g in background restricted; do
      [ -f "/dev/cpuctl/$_g/cpu.uclamp.max" ] && bg_uput "/dev/cpuctl/$_g/cpu.uclamp.max" "$_uc_v"
    done
    _ud="uclamp.max ${_uc_v}%$([ "$_rel" = 1 ] && echo " (${_uc}% of the little cores' top speed)")"
  else
    _ud="uclamp stock"
  fi
  # system-background (sync, backup, media scan, updates of Android itself): its own uclamp.max (0 = stock),
  # and latency_sensitive off so the scheduler can pack that work on cores already awake
  _su=$(rng bg_sys_uclamp 90 10 100)
  _sg=/dev/cpuctl/system-background
  _su_v=$(bg_uval "$_su")
  if [ -n "$_su_v" ] && [ -f "$_sg/cpu.uclamp.max" ]; then
    bg_uput "$_sg/cpu.uclamp.max" "$_su_v" && _ud="$_ud, system background ${_su_v}%"
  fi
  if [ "$(cfg bg_sys_latency 1)" = 1 ] && [ -f "$_sg/cpu.uclamp.latency_sensitive" ]; then
    [ "$(rd "$_sg/cpu.uclamp.latency_sensitive")" = 0 ] || wn "$_sg/cpu.uclamp.latency_sensitive" 0
    [ "$(rd "$_sg/cpu.uclamp.latency_sensitive")" = 0 ] && _ud="$_ud, system background latency_sensitive 0"
  fi
  # always-running logging / diagnostic daemons and light HALs into the background groups
  # (never vibrator or lights: haptics and brightness need fast, on-time CPU)
  _dm=0
  if [ "$(cfg bg_daemons 1)" = 1 ] && [ -f /dev/cpuset/background/tasks ]; then
    for _pid in $(ps -Ao pid,args 2>/dev/null | awk 'NR > 1 { a = $2; sub(/.*\//, "", a)
        if (a ~ /^(logd|statsd|traced|traced_probes|tombstoned|diag-router|diag_mdlog|ipacm-diag|subsystem_ramdump|mobile_log_d|connsyslogger|mdlogger)$/ ||
            a ~ /^emdlogger[0-9]*$/ || a ~ /hardware\.(atrace|memtrack|usb)([@.-]|$)/ ||
            a ~ /^\[(f2fs_gc|kgsl_low_prio)/) print $1 }'); do
      _mv=0
      for _t in /proc/"$_pid"/task/*; do
        _t=${_t##*/}
        { echo "$_t" > /dev/cpuset/background/tasks; } 2>/dev/null && _mv=1
        [ -f /dev/cpuctl/background/tasks ] && { echo "$_t" > /dev/cpuctl/background/tasks; } 2>/dev/null
      done
      [ "$_mv" = 1 ] && _dm=$((_dm + 1))
    done
    [ "$_dm" -gt 0 ] && cnt_ok
  fi
  fin bg_cpuset "background -> CPU ${_range:-?}, $_ud$([ "$_dm" -gt 0 ] && echo ", $_dm system daemons moved to background")"
}

f_blur_off_verify() {
  # props are set in post-fs-data; here only the persistent window-blur setting
  if on blur_off; then
    cnt_reset
    set_s blur_off global disable_window_blurs 1
    cmd window disable-blur 1 </dev/null >/dev/null 2>&1
    fin blur_off "window blur off + HyperOS blur props"
  else
    restore_feature blur_off
    st blur_off off
  fi
}

# Big-endian u32 array from a device-tree property -> decimal list
hc_dt_u32() {
  for _h in $(od -An -v -tx1 "$1" 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) b[n++] = $i }
      END { for (i = 0; i + 3 < n; i += 4) print b[i] b[i+1] b[i+2] b[i+3] }'); do
    printf '%d ' "0x$_h"
  done
}

# Charge current limit through the charger thermal level: battery/charge_control_limit (newer Qualcomm,
# MediaTek), else battery/system_temp_level (older Qualcomm, levels in num_system_temp_levels). A kernel
# with neither gets the charge current limit itself (hc_cc_ma)
f_charge_cool() {
  # charge_cool.level / .node: the level and node the battery keeper holds while charging (mi_thermald and
  # the end of a charging pause can set a looser one). charge_cool.ma: the same for the mA fallback
  rm -f "$HC_DATA/charge_cool.level" "$HC_DATA/charge_cool.node" "$HC_DATA/charge_cool.ma"
  _ma=$(num charge_cool 0)
  case "$_ma" in 1) _ma=3000 ;; 2) _ma=2000 ;; 3) _ma=1500 ;; esac
  [ "$_ma" = 0 ] && { st charge_cool off; return; }
  [ "$_ma" -lt 500 ] && _ma=500
  [ "$_ma" -gt 12000 ] && _ma=12000
  _ua=$((_ma * 1000))
  cnt_reset
  _B=/sys/class/power_supply/battery
  # _off: device-tree element k is level k+_off (qti_battery_charger 1, older smb drivers 0)
  _n=""; _mx=""; _off=1; _nn=charge_control_limit
  if [ -e "$_B/charge_control_limit" ]; then
    _mx=$(rd "$_B/charge_control_limit_max")
    case "$_mx" in ''|*[!0-9]*|0|1) _mx="" ;; *) _n=$_B/charge_control_limit ;; esac
  fi
  if [ -z "$_n" ] && [ -e "$_B/system_temp_level" ]; then
    _mx=$(rd "$_B/num_system_temp_levels")
    case "$_mx" in ''|*[!0-9]*|0|1) _mx="" ;; *) _n=$_B/system_temp_level; _off=0; _nn=system_temp_level ;; esac
  fi
  if [ -z "$_n" ]; then
    hc_cc_ma "$_ma"
    return
  fi

  _lv=""; _lua=""; _tbl=""; _how=""
  _cal=$HC_DATA/charge_levels.conf
  # 0) level picked directly in the WebUI (charge_cool_level), used as-is
  _fl=$(num charge_cool_level 0)
  [ "$_fl" -ge "$_mx" ] && log "  charge_cool: level $_fl ignored (this charger has 0-$((_mx - 1)))"
  if [ "$_fl" -ge 1 ] && [ "$_fl" -lt "$_mx" ]; then
    _lv=$_fl; _how="chosen level"
    _m=$(sed -n "s/^$_fl=//p" "$_cal" 2>/dev/null | tail -n 1)
    case "$_m" in ''|*[!0-9]*) ;; *) _lua=$((_m * 1000)); _how="chosen level, measured" ;; esac
  fi
  # 1) measured table from the WebUI calibration (level=mA), most accurate
  if [ -z "$_lv" ] && [ -f "$_cal" ]; then
    _i=1
    while [ "$_i" -lt "$_mx" ]; do
      _m=$(sed -n "s/^$_i=//p" "$_cal" | tail -n 1)
      case "$_m" in ''|*[!0-9]*) ;; *)
        # ignore levels that (almost) stop charging
        if [ "$_m" -ge 300 ] && [ "$_m" -le "$_ma" ]; then _lv=$_i; _lua=$((_m * 1000)); break; fi ;;
      esac
      _i=$((_i + 1))
    done
    [ -n "$_lv" ] && _how="calibrated"
  fi
  # 2) current per level from the device tree (level 0 = no limit)
  if [ -z "$_lv" ]; then
    # exact property only (not *-step / wireless tables)
    _tf=$(find /proc/device-tree -name 'qcom,thermal-mitigation' 2>/dev/null | head -n 1)
    [ -n "$_tf" ] && _tbl=$(hc_dt_u32 "$_tf")
  fi
  if [ -z "$_lv" ] && [ -n "$_tbl" ]; then
    _i=0; _last=""; _lastua=""
    for _v in $_tbl; do
      _l=$((_i + _off))
      if [ "$_l" -ge 1 ] && [ "$_l" -lt "$_mx" ] && [ "$_v" -gt 0 ]; then
        _last=$_l; _lastua=$_v
        if [ -z "$_lv" ] && [ "$_v" -le "$_ua" ]; then _lv=$_l; _lua=$_v; fi
      fi
      _i=$((_i + 1))
    done
    # target below every non-zero level: use the lowest level that still charges
    [ -z "$_lv" ] && { _lv=$_last; _lua=$_lastua; }
    [ -n "$_lv" ] && _how="DT table"
  fi
  if [ -z "$_lv" ]; then
    # no table: linear estimate between the top current (level 0: ~12 A, older Qualcomm ~4 A) and level max-1
    _top=12000; [ "$_off" = 0 ] && _top=4000
    [ "$_ma" -ge "$_top" ] && _ma=$((_top - 1))
    _lv=$(( (_top - _ma) * (_mx - 1) / (_top - 500) ))
    [ "$_lv" -lt 1 ] && _lv=1
    _how="estimate - run Calibrate in the WebUI for exact mA"
  fi
  [ "$_lv" -ge "$_mx" ] && _lv=$((_mx - 1))

  wn "$_n" "$_lv"
  sleep 2
  _rb=$(rd "$_n")
  if [ "$HC_OK" -gt 0 ] && [ "$_rb" != "$_lv" ]; then
    st charge_cool failed "level $_lv written to $_nn but reads $_rb (overridden by the thermal service)"
    return
  fi
  echo "$_lv" > "$HC_DATA/charge_cool.level"
  echo "$_n" > "$HC_DATA/charge_cool.node"
  fin charge_cool "thermal level $_lv/$_mx ($_nn)${_lua:+ = $((_lua / 1000)) mA} ($_how), held by the battery keeper while charging$(hc_cc_when); the thermal service may set a stricter level when hot"
}
# " from N C" when Cooler charging holds its limit only while the battery is warm (charge_cool_temp)
hc_cc_when() {
  _w=$(num charge_cool_temp 0)
  [ "$_w" -gt 0 ] && echo " from $_w C (let go at $((_w - 2)) C)"
  return 0
}
# hc_cc_ma <mA>: no charger level node: the charge current limit itself (mA or uA, as the node reads),
# only ever lowered (a stock limit already under it stays). node|original|target goes to charge_cool.ma
# for the battery keeper (a replug can reset it) and for Revert / uninstall
hc_cc_ma() {
  _P=/sys/class/power_supply
  for _c in "$_P/battery/constant_charge_current_max" "$_P/battery/constant_charge_current" \
            "$_P/main/constant_charge_current_max"; do
    [ -e "$_c" ] || continue
    _o=$(rd "$_c"); case "$_o" in ''|*[!0-9]*|0) continue ;; esac
    # counted per node: a node that refused the value does not make the next one partial
    cnt_reset
    if [ "$_o" -gt 100000 ]; then _t=$(($1 * 1000)); _u=1000; else _t=$1; _u=1; fi
    _cn=${_c#"$_P/"}
    if [ "$_o" -le "$_t" ]; then
      cnt_ok
      fin charge_cool "the charge current limit is already $((_o / _u)) mA ($_cn), at or under $1 mA: left as it is"
      return
    fi
    wn "$_c" "$_t"
    sleep 1
    _rb=$(rd "$_c")
    # the driver may round to its own step: anything under the old value and at most 5% over the target is fine
    case "$_rb" in ''|*[!0-9]*) _rb=$_o ;; esac
    if [ "$_rb" -lt "$_o" ] && [ "$_rb" -le $((_t + _t / 20)) ]; then
      echo "$_c|$_o|$_rb" > "$HC_DATA/charge_cool.ma"
      fin charge_cool "charge current limit $((_rb / _u)) mA on $_cn (was $((_o / _u)) mA; this kernel has no charger levels), held by the battery keeper while charging$(hc_cc_when)"
      return
    fi
    { echo "$_o" > "$_c"; } 2>/dev/null
    log "  charge_cool: $_cn did not take $_t (reads $_rb), next node"
  done
  st charge_cool skipped "no charger level (charge_control_limit / system_temp_level) and no writable charge current limit on this kernel"
}

# drop a Doze whitelist entry recorded by <feature> (older builds of the screen-off profile),
# or hand it to protect_apps when that feature still wants the app
hc_wl_release() {
  _pp=",$(cfg protect_pkgs ""),"
  if on protect_apps && [ "${_pp#*,"$2",}" != "$_pp" ]; then
    sed -i "s#^$1|wl|-|$2|#protect_apps|wl|-|$2|#" "$HC_ROMBAK"
  else
    restore_feature "$1" "$2"
  fi
}
# Screen-off keeper: one small keeper serves the screen-off features (soff_watch.sh)
hc_soff_pid() {
  _sp=$(cat "$HC_DATA/soff_watch.pid" 2>/dev/null)
  case "$_sp" in ''|*[!0-9]*) return 1 ;; esac
  grep -q soff_watch "/proc/$_sp/cmdline" 2>/dev/null && echo "$_sp"
}
f_soff_prof() {
  # the old keeper restores its values when it is stopped
  if _sp=$(hc_soff_pid); then
    kill "$_sp" 2>/dev/null
    # it finishes its current sleep, writes the saved values back, then exits
    _i=0; while [ "$_i" -lt 6 ] && [ -d "/proc/$_sp" ]; do sleep 1; _i=$((_i + 1)); done
    # a keeper stuck in a node write must not keep running next to the new one
    if [ -d "/proc/$_sp" ] && grep -q soff_watch "/proc/$_sp/cmdline" 2>/dev/null; then
      kill -9 "$_sp" 2>/dev/null
      _i=0; while [ "$_i" -lt 2 ] && [ -d "/proc/$_sp" ]; do sleep 1; _i=$((_i + 1)); done
    fi
  fi
  rm -f "$HC_DATA/soff_watch.pid"
  # values a killed keeper left behind, or a restore that failed while the screen turned on
  _slib=$MODDIR/common/soff_restore.sh
  [ -f "$_slib" ] || _slib=$HC_DATA/soff_restore.sh
  if [ -f "$_slib" ]; then
    # shellcheck source=/dev/null
    . "$_slib"
    [ -s "$HC_DATA/soff_watch.save" ] && hc_soff_restore "$HC_DATA/soff_watch.save"
    [ -s "$HC_DATA/wlh.save" ] && hc_wlh_restore "$HC_DATA/wlh.save"
  fi
  # Location / Bluetooth left off by a keeper that was killed (or a reboot) while the screen was off
  RSAVE=$HC_DATA/soff_radio.save
  DSAVE=$HC_DATA/soff_data.save
  # sensor pauses (soff_sensors) live in sensorservice memory only: a reboot already cleared them
  rm -f "$HC_DATA/soff_sensors.save"
  # shellcheck source=/dev/null
  [ -f "$MODDIR/common/radio.sh" ] && . "$MODDIR/common/radio.sh" && { radio_restore; data_restore; }
  # gc_urgent / wake lock left by a GC run that was cut by a reboot or a killed keeper
  [ -f "$MODDIR/common/f2gc.sh" ] && . "$MODDIR/common/f2gc.sh" && gcf_restore restart
  # one keeper serves Wi-Fi keep (wifi_keep), app compaction (x_compact)
  # Location / Bluetooth off (soff_radio) and mobile data / NFC off (soff_data)
  _prof=0
  _wfk=0; on wifi_keep && _wfk=1
  _cmp=0; on x_compact && _cmp=1
  _rad=0; on soff_radio && _rad=1
  _dat=0; on soff_data && _dat=1
  _gcf=0; on f2fs_gc && _gcf=1
  _dxf=0; on x_dexopt_auto && _dxf=1
  _dra=0; on drain_alert && _dra=1
  _hib=0; on hibernate && _hib=1
  _wlh=0; on wl_hunt && _wlh=1
  _alh=0; on alarm_hunt && _alh=1
  _sns=0; on soff_sensors && _sns=1
  # 5G off during screen-off: decided by f_nr_off (runs before this)
  _nrs=${HC_NRS:-0}; _nrm=${HC_NRMIN:-5}
  _dxm=speed-profile
  case "$(cfg x_dexopt_mode 1)" in 2) _dxm=speed ;; 3) _dxm=everything ;; esac
  # Doze whitelist entries added by older builds (Deep Doze option)
  # shellcheck disable=SC2013
  for _p in $(grep "^soff_prof|wl|" "$HC_ROMBAK" 2>/dev/null | cut -d'|' -f4); do hc_wl_release soff_prof "$_p"; done
  rm -f "$HC_DATA/soff_watch.state" "$HC_DATA/compact.state"
  [ "$_gcf" = 0 ] && rm -f "$HC_DATA/f2fs_gc.state"
  [ "$_wfk" = 0 ] && st wifi_keep off
  [ "$_cmp" = 0 ] && st x_compact off
  [ "$_rad" = 0 ] && st soff_radio off
  [ "$_dat" = 0 ] && st soff_data off
  [ "$_gcf" = 0 ] && st f2fs_gc off
  [ "$_dxf" = 0 ] && st x_dexopt_auto off
  [ "$_dra" = 0 ] && st drain_alert off
  [ "$_hib" = 0 ] && st hibernate off
  [ "$_wlh" = 0 ] && st wl_hunt off
  if [ "$_alh" = 0 ]; then restore_feature alarm_hunt; st alarm_hunt off; fi
  [ "$_sns" = 0 ] && st soff_sensors off
  _snm=10
  if [ "$_sns" = 1 ]; then
    _snm=$(rng soff_sensors_min 10 5 120); [ "$_snm" = 0 ] && _snm=10
    case "$(cmd sensorservice help </dev/null 2>&1)" in
      *set-uid-state*) ;;
      *) st soff_sensors skipped "this Android has no 'cmd sensorservice set-uid-state'"; _sns=0 ;;
    esac
  fi
  [ "$_prof" = 0 ] && [ "$_wfk" = 0 ] && [ "$_cmp" = 0 ] && [ "$_rad" = 0 ] && [ "$_gcf" = 0 ] && [ "$_dxf" = 0 ] && [ "$_dra" = 0 ] && [ "$_hib" = 0 ] && [ "$_dat" = 0 ] && [ "$_nrs" = 0 ] && [ "$_wlh" = 0 ] && [ "$_alh" = 0 ] && [ "$_sns" = 0 ] && return
  _sc=30; _sg=1; _sb=1; _st=0; _cc=0
  if [ "$_wfk" = 1 ]; then
    command -v svc >/dev/null 2>&1 && command -v cmd >/dev/null 2>&1 || {
      st wifi_keep skipped "no svc/cmd command on this Android"
      _wfk=0
      [ "$_prof" = 0 ] && [ "$_cmp" = 0 ] && [ "$_rad" = 0 ] && [ "$_gcf" = 0 ] && [ "$_dxf" = 0 ] && [ "$_dra" = 0 ] && [ "$_hib" = 0 ] && [ "$_dat" = 0 ] && [ "$_nrs" = 0 ] && [ "$_wlh" = 0 ] && [ "$_alh" = 0 ] && [ "$_sns" = 0 ] && return
    }
  fi
  if [ "$_cmp" = 1 ]; then
    _co=$(cmd activity compact </dev/null 2>&1)
    case "$_co" in ''|*"Unknown command"*|*"unknown command"*)
      st x_compact skipped "this ROM has no 'cmd activity compact'"
      _cmp=0
      [ "$_prof" = 0 ] && [ "$_wfk" = 0 ] && [ "$_rad" = 0 ] && [ "$_gcf" = 0 ] && [ "$_dxf" = 0 ] && [ "$_dra" = 0 ] && [ "$_hib" = 0 ] && [ "$_dat" = 0 ] && [ "$_nrs" = 0 ] && [ "$_wlh" = 0 ] && [ "$_alh" = 0 ] && [ "$_sns" = 0 ] && return ;;
    esac
  fi
  _rbt=0; _rmin=5
  if [ "$_rad" = 1 ]; then
    _rbt=$(cfg soff_radio_bt 0); [ "$_rbt" = 1 ] || _rbt=0
    _rmin=$(rng soff_radio_min 5 5 120); [ "$_rmin" = 0 ] && _rmin=5
    command -v settings >/dev/null 2>&1 && command -v cmd >/dev/null 2>&1 || {
      st soff_radio skipped "no settings/cmd command on this Android"
      _rad=0
      [ "$_prof" = 0 ] && [ "$_wfk" = 0 ] && [ "$_cmp" = 0 ] && [ "$_gcf" = 0 ] && [ "$_dxf" = 0 ] && [ "$_dra" = 0 ] && [ "$_hib" = 0 ] && [ "$_dat" = 0 ] && [ "$_nrs" = 0 ] && [ "$_wlh" = 0 ] && [ "$_alh" = 0 ] && [ "$_sns" = 0 ] && return
    }
  fi
  _dmin=5; _dmob=1; _dnfc=1
  if [ "$_dat" = 1 ]; then
    _dmin=$(rng soff_data_min 5 5 120); [ "$_dmin" = 0 ] && _dmin=5
    _dmob=$(cfg soff_data_mobile 1); [ "$_dmob" = 0 ] || _dmob=1
    _dnfc=$(cfg soff_data_nfc 1); [ "$_dnfc" = 0 ] || _dnfc=1
    if [ "$_dmob" = 0 ] && [ "$_dnfc" = 0 ]; then
      st soff_data skipped "both mobile data and NFC are unticked"
      _dat=0
    elif ! command -v settings >/dev/null 2>&1 || ! command -v svc >/dev/null 2>&1; then
      st soff_data skipped "no settings/svc command on this Android"
      _dat=0
    fi
    [ "$_prof" = 0 ] && [ "$_wfk" = 0 ] && [ "$_cmp" = 0 ] && [ "$_rad" = 0 ] && [ "$_dat" = 0 ] && [ "$_gcf" = 0 ] && [ "$_dxf" = 0 ] && [ "$_dra" = 0 ] && [ "$_hib" = 0 ] && [ "$_nrs" = 0 ] && [ "$_wlh" = 0 ] && [ "$_alh" = 0 ] && [ "$_sns" = 0 ] && return
  fi
  _gcb=4; _gct=1; _gcm=45
  if [ "$_gcf" = 1 ]; then
    _gcb=$(rng f2fs_gc_gb 4 1 15); [ "$_gcb" = 0 ] && _gcb=4
    _gct=$(cfg f2fs_gc_trim 1); [ "$_gct" = 0 ] || _gct=1
    _gcm=$(rng f2fs_gc_temp 45 41 50); [ "$_gcm" = 0 ] && _gcm=45
    if [ ! -f "$MODDIR/common/f2gc.sh" ]; then
      st f2fs_gc skipped "f2gc.sh missing"; _gcf=0
    elif ! _gcd=$(gcf_dev); then
      st f2fs_gc skipped "/data is not F2FS or this kernel has no gc_urgent / unusable nodes"; _gcf=0
    fi
    [ "$_prof" = 0 ] && [ "$_wfk" = 0 ] && [ "$_cmp" = 0 ] && [ "$_rad" = 0 ] && [ "$_gcf" = 0 ] && [ "$_dxf" = 0 ] && [ "$_dra" = 0 ] && [ "$_hib" = 0 ] && [ "$_dat" = 0 ] && [ "$_nrs" = 0 ] && [ "$_wlh" = 0 ] && [ "$_alh" = 0 ] && [ "$_sns" = 0 ] && return
  fi
  if [ "$_dxf" = 1 ]; then
    if [ ! -f "$MODDIR/common/dxauto.sh" ] || [ ! -f "$MODDIR/common/dexopt.sh" ]; then
      st x_dexopt_auto skipped "dxauto.sh / dexopt.sh missing"; _dxf=0
    elif ! command -v cmd >/dev/null 2>&1 || ! cmd package </dev/null 2>&1 | grep -q compile; then
      st x_dexopt_auto skipped "this ROM has no 'cmd package compile'"; _dxf=0
    fi
    [ "$_prof" = 0 ] && [ "$_wfk" = 0 ] && [ "$_cmp" = 0 ] && [ "$_rad" = 0 ] && [ "$_gcf" = 0 ] && [ "$_dxf" = 0 ] && [ "$_dra" = 0 ] && [ "$_hib" = 0 ] && [ "$_dat" = 0 ] && [ "$_nrs" = 0 ] && [ "$_wlh" = 0 ] && [ "$_alh" = 0 ] && [ "$_sns" = 0 ] && return
  fi
  _bl=""
  for _b in /sys/class/backlight/*/brightness /sys/class/leds/lcd-backlight/brightness; do
    [ -f "$_b" ] && { _bl=${_b#/sys/class/}; break; }
  done
  if command -v nice >/dev/null 2>&1; then
    nohup nice -n 19 sh "$MODDIR/common/soff_watch.sh" "$_sc" "$_sg" "$_sb" "$_st" "$_cc" "$_prof" "$_wfk" "$_cmp" "$_rad" "$_rbt" "$_rmin" "$_gcf" "$_gcb" "$_gct" "$_gcm" "$_dxf" "$_dxm" "$_dat" "$_dmin" "$_dmob" "$_dnfc" "$_dra" "$_hib" "$_nrs" "$_nrm" "$_wlh" "$_alh" "$_sns" "$_snm" >/dev/null 2>&1 &
  else
    nohup sh "$MODDIR/common/soff_watch.sh" "$_sc" "$_sg" "$_sb" "$_st" "$_cc" "$_prof" "$_wfk" "$_cmp" "$_rad" "$_rbt" "$_rmin" "$_gcf" "$_gcb" "$_gct" "$_gcm" "$_dxf" "$_dxm" "$_dat" "$_dmin" "$_dmob" "$_dnfc" "$_dra" "$_hib" "$_nrs" "$_nrm" "$_wlh" "$_alh" "$_sns" "$_snm" >/dev/null 2>&1 &
  fi
  _i=0
  while [ "$_i" -lt 5 ] && ! hc_soff_pid >/dev/null; do sleep 1; _i=$((_i + 1)); done
  if _sp=$(hc_soff_pid); then
    [ "$_wfk" = 1 ] && st wifi_keep applied "Wi-Fi turned back on when the ROM switches it off while the screen is off, seen at once through Wi-Fi link events, timer every 60 s (keeper pid $_sp, shared with the other screen-off features; Wi-Fi you switch off yourself stays off)"
    if [ "$_dat" = 1 ]; then
      _dwh="mobile data and NFC"; [ "$_dnfc" = 0 ] && _dwh="mobile data"; [ "$_dmob" = 0 ] && _dwh="NFC"
      st soff_data applied "$_dwh switched off after ${_dmin} min of screen-off and back on when the screen turns on; mobile data waits during calls, audio and tethering (keeper pid $_sp, shared with the other screen-off features)"
    fi
    [ "$_rad" = 1 ] && st soff_radio applied "Location$([ "$_rbt" = 1 ] && echo " and Bluetooth") switched off after ${_rmin} min of screen-off and back on when the screen turns on; if a switch is still on, it is retried every 5 min (keeper pid $_sp, shared with the other screen-off features)"
    if [ "$_gcf" = 1 ]; then
      _gw="F2FS garbage collection (gc_urgent, up to 7 min) when the screen was off 10 min, once a week, when unusable space is at least ${_gcb} GB; no charger needed (30% battery when not charging); battery under $((_gcm - 5)) C to start, stops at ${_gcm} C, under 20% battery or when the screen turns on"
      st f2fs_gc applied "$_gw$([ "$_gct" = 1 ] && echo ", fstrim at most weekly") (keeper pid $_sp, shared with the other screen-off features)"
    fi
    [ "$_dxf" = 1 ] && st x_dexopt_auto applied "apps optimized (dex2oat $_dxm, 1 at a time, no force recompile) when the screen was off 10 min, once a week; battery under 40 C to start, stops at 45 C, under 15% battery or when the screen turns on; charger not needed, but without one the battery must be at least 40% (keeper pid $_sp, shared with the other screen-off features)"
    if [ "$_hib" = 1 ]; then
      _hbm=stopped; [ "$(cfg hibernate_mode stop)" = kill ] && _hbm="background processes closed"
      st hibernate applied "apps running in the background (user apps and preinstalled apps with a launcher icon) $_hbm $(cfg hibernate_min 5) min after the screen goes off, once per screen-off, not while charging; Protected apps, default and bound apps, alarm clocks and apps still in use are skipped (keeper pid $_sp, shared with the other screen-off features)"
    fi
    [ "$_wlh" = 1 ] && st wl_hunt applied "after $(cfg wl_hunt_min 10) min of screen-off (on battery), an app holding a wake lock for that long loses it until the screen turns on; music, calls, protected, default and bound apps never (keeper pid $_sp, checks at most every 10 min while the phone is awake anyway)"
    [ "$_sns" = 1 ] && st soff_sensors applied "after ${_snm} min of screen-off, user apps that still listen to sensors (step, motion, light...) get no sensor events until the screen turns on; calls, audio, foreground services and Protected apps never (keeper pid $_sp, one look per screen-off period)"
    [ "$_alh" = 1 ] && st alarm_hunt applied "at a screen-off, at most every 6 h: user apps waking the phone $(cfg alarm_hunt_rate 30) times an hour or more go to the rare bucket until you open them; protected and essential apps never (keeper pid $_sp)"
    if [ "$_dra" = 1 ]; then
      _drw="drain of each screen-off period of 30 min or more (not charging) in Recent activity"
      [ "$(cfg drain_alert_notify 1)" = 0 ] || _drw="$_drw, notification at $(cfg drain_alert_rate 1.5)%/h or more (1 h or more, 2% or more lost)"
      [ "$(cfg drain_cause 1)" = 0 ] || _drw="$_drw; user app with $(cfg drain_cause_min 10) min or more of wake locks named when the drain was 1%/h or more (battery stats read at screen-off and, then, at screen-on)"
      st drain_alert applied "$_drw (keeper pid $_sp, shared with the other screen-off features)"
    fi
    [ "$_cmp" = 1 ] && st x_compact applied "background apps compacted 90 s after the screen goes off when free RAM is under 30% (keeper pid $_sp, shared with the other screen-off features, at most every 20 min)"
  else
    [ "$_wfk" = 1 ] && st wifi_keep failed "keeper did not start"
    [ "$_rad" = 1 ] && st soff_radio failed "keeper did not start"
    [ "$_dat" = 1 ] && st soff_data failed "keeper did not start"
    [ "$_gcf" = 1 ] && st f2fs_gc failed "keeper did not start"
    [ "$_dxf" = 1 ] && st x_dexopt_auto failed "keeper did not start"
    [ "$_cmp" = 1 ] && st x_compact failed "keeper did not start"
    [ "$_dra" = 1 ] && st drain_alert failed "keeper did not start"
    [ "$_sns" = 1 ] && st soff_sensors failed "keeper did not start"
    [ "$_hib" = 1 ] && st hibernate failed "keeper did not start"
    [ "$_wlh" = 1 ] && st wl_hunt failed "keeper did not start"
    [ "$_alh" = 1 ] && st alarm_hunt failed "keeper did not start"
  fi
}

# The "Charge limit ~80%" feature was removed: stop an old keeper and give the night charging
# flag back, only when HyperCool set it (marker / keeper state) and the battery keeper is not holding it
f_charge_limit_gone() {
  _cw=$(cat "$HC_DATA/chg_watch.pid" 2>/dev/null)
  case "$_cw" in ''|*[!0-9]*) ;; *) grep -q chg_watch "/proc/$_cw/cmdline" 2>/dev/null && { kill "$_cw" 2>/dev/null; sleep 2; } ;; esac
  if [ -f "$HC_DATA/chg_watch.set" ] || [ -f "$HC_DATA/chg_watch.state" ]; then
    for _n in /sys/class/qcom-battery/night_charging /sys/class/power_supply/battery/night_charging; do
      [ -e "$_n" ] || continue
      grep -q "^$_n|" "$HC_DATA/batp.save" 2>/dev/null && continue
      { echo 0 > "$_n"; } 2>/dev/null
    done
  fi
  rm -f "$HC_DATA"/chg_watch.* 2>/dev/null
  return 0
}

# The "Hold charge at a set level" feature was removed: put back anything an older version left cut and drop its files
f_charge_hold_gone() {
  _hp=$(cat "$HC_DATA/charge_hold.pid" 2>/dev/null)
  case "$_hp" in ''|*[!0-9]*) ;; *) grep -q charge_hold "/proc/$_hp/cmdline" 2>/dev/null && { kill "$_hp" 2>/dev/null; sleep 2; } ;; esac
  if [ -s "$HC_DATA/charge_hold.save" ]; then
    while IFS='|' read -r _hn _hv; do
      [ -n "$_hn" ] && [ -e "$_hn" ] && { chmod u+w "$_hn" 2>/dev/null; echo "$_hv" > "$_hn" 2>/dev/null; }
    done < "$HC_DATA/charge_hold.save"
  fi
  rm -f "$HC_DATA"/charge_hold.* 2>/dev/null
  return 0
}

# ================================================================ DRAIN (kernel)

f_cpu_idle() {
  on cpu_idle || { st cpu_idle off; return; }
  cnt_reset
  if on_qcom_ok; then
    [ -f /sys/module/qcom_lpm/parameters/sleep_disabled ] && wn /sys/module/qcom_lpm/parameters/sleep_disabled N
    [ -f /sys/module/lpm_levels/parameters/sleep_disabled ] && wn /sys/module/lpm_levels/parameters/sleep_disabled 0
  fi
  # MediaTek: generic cpuidle states below cover mtk-cpuidle / psci idle states
  _re=0
  for _s in /sys/devices/system/cpu/cpu*/cpuidle/state*/disable; do
    [ -f "$_s" ] || continue
    if [ "$(rd "$_s")" = "1" ]; then wn "$_s" 0 && _re=$((_re + 1)); fi
  done
  [ "$HC_OK" = 0 ] && [ "$HC_FAIL" = 0 ] && [ -d /sys/devices/system/cpu/cpu0/cpuidle ] && HC_OK=1
  fin cpu_idle "deep idle states checked: all on ($_re re-enabled)"
}

f_ufs_pm() {
  on ufs_pm || { st ufs_pm off; return; }
  cnt_reset
  for _u in /sys/devices/platform/soc/*.ufshc /sys/devices/platform/*.ufshc \
            /sys/devices/platform/soc/*.ufshci /sys/devices/platform/*.ufshci; do
    [ -d "$_u" ] || continue
    case "$_u" in *.ufshci) on_mtk_ok || continue ;; *) on_qcom_ok || continue ;; esac
    for _n in clkgate_enable clkscale_enable hibern8_on_idle_enable; do
      [ -f "$_u/$_n" ] && wn "$_u/$_n" 1
    done
  done
  fin ufs_pm "UFS clock gating / scaling / hibern8"
}

f_vm_tune() {
  on vm_tune || { st vm_tune off; return; }
  _wb=$(rng vm_writeback 6000 500 6000)
  _sti=$(rng vm_stat_interval 60 1 60)
  _dbr=$(rng vm_dirty_bg 20 0 50)
  _dr=$(rng vm_dirty 40 0 80)
  cnt_reset
  _v=/proc/sys/vm
  [ "$_wb" -gt 0 ] && wn "$_v/dirty_writeback_centisecs" "$_wb"
  [ "$_wb" -gt 0 ] && wn "$_v/dirty_expire_centisecs" "$_wb"
  [ "$_dbr" -gt 0 ] && wn "$_v/dirty_background_ratio" "$_dbr"
  [ "$_dr" -gt 0 ] && wn "$_v/dirty_ratio" "$_dr"
  [ "$_sti" -gt 0 ] && wn "$_v/stat_interval" "$_sti"
  # 0 means "keep the stock value": say that instead of showing 0 s / 0 %
  _d=""
  [ "$_wb" -gt 0 ] && _d="writeback $((_wb / 100))s"
  [ "$_sti" -gt 0 ] && _d="${_d:+$_d, }vmstat ${_sti}s"
  if [ "$_dbr" -gt 0 ] || [ "$_dr" -gt 0 ]; then
    _d="${_d:+$_d, }dirty ${_dbr}/${_dr}%"
  else
    _d="${_d:+$_d, }dirty stock"
  fi
  fin vm_tune "${_d:-stock writeback and vmstat values}"
}

f_io_tune() {
  on io_tune || { st io_tune off; return; }
  cnt_reset
  for _q in /sys/block/sd*/queue /sys/block/mmcblk*/queue /sys/block/dm-*/queue; do
    [ -d "$_q" ] || continue
    [ -f "$_q/iostats" ] && wn "$_q/iostats" 0
    [ -f "$_q/add_random" ] && wn "$_q/add_random" 0
  done
  fin io_tune "I/O accounting & entropy sampling off"
}

f_debug_off() {
  on debug_off || { st debug_off off; return; }
  cnt_reset
  wn /proc/sys/kernel/printk "0 4 1 4"
  [ -f /proc/sys/kernel/printk_devkmsg ] && wn /proc/sys/kernel/printk_devkmsg off
  [ -f /proc/sys/kernel/sched_schedstats ] && wn /proc/sys/kernel/sched_schedstats 0
  [ -f /proc/sys/kernel/nmi_watchdog ] && wn /proc/sys/kernel/nmi_watchdog 0
  [ -f /proc/sys/kernel/perf_cpu_time_max_percent ] && wn /proc/sys/kernel/perf_cpu_time_max_percent 2
  [ -f /proc/sys/debug/exception-trace ] && wn /proc/sys/debug/exception-trace 0
  on_qcom_ok && for _n in /sys/module/subsystem_restart/parameters/enable_ramdumps \
            /sys/module/subsystem_restart/parameters/enable_mini_ramdumps; do
    [ -f "$_n" ] && wn "$_n" 0
  done
  # MediaTek: kernel printk to UART off, MTK scheduler / perf tracers off
  on_mtk_ok && [ -f /proc/mtprintk ] && { { echo 0 > /proc/mtprintk; } 2>/dev/null && cnt_ok; }
  on_mtk_ok && for _n in /sys/module/mtk_sched/parameters/debug /sys/kernel/fpsgo/common/fpsgo_debug; do
    [ -f "$_n" ] && wn "$_n" 0
  done
  for _t in /sys/kernel/tracing/tracing_on /sys/kernel/debug/tracing/tracing_on; do
    [ -f "$_t" ] && wn "$_t" 0
  done
  # the main ftrace buffer back to RAM (a trace tool sets its own size when it starts), tracepoints
  # not copied to the kernel log, no BPF run-time statistics
  for _t in /sys/kernel/tracing /sys/kernel/debug/tracing; do
    [ -f "$_t/buffer_size_kb" ] && [ "$(rd "$_t/tracing_on")" = 0 ] && { wn "$_t/buffer_size_kb" 1; break; }
  done
  [ -f /proc/sys/kernel/tracepoint_printk ] && wn /proc/sys/kernel/tracepoint_printk 0
  [ -f /proc/sys/kernel/bpf_stats_enabled ] && wn /proc/sys/kernel/bpf_stats_enabled 0
  _dm=0
  for _d in /sys/module/*/parameters/debug_mask; do
    [ -f "$_d" ] || continue
    [ "$(rd "$_d")" = "0" ] && continue
    { echo 0 > "$_d"; } 2>/dev/null && _dm=$((_dm + 1))
  done
  fin debug_off "log/trace/ramdump quiet, $_dm debug masks cleared"
}

# Wakelocks that carry push messages, calls, alarms or connectivity
hc_wl_notify() {
  _lw=$(echo "$1" | tr '[:upper:]' '[:lower:]')
  case "$_lw" in
    *rx*|*ipa*|*wow*|*netmgr*|*netlink*|*rmnet*|*qmi*|*ril*|*radio*|*modem*|*ims*|\
    *alarm*|*timerfd*|*fcm*|*gcm*|*push*|*bluetooth*|*_bt_*|*powermanager*|\
    *wlan_wake*|*wlan_ctrl*|*data*|*sms*|*call*) return 0 ;;
  esac
  return 1
}

f_wakelock_block() {
  on wakelock_block || { st wakelock_block off; return; }
  cnt_reset
  _wl=""; _kept=""
  for _w in $(cfg wl_list "" | tr ';' ' '); do
    if hc_wl_notify "$_w"; then _kept="$_kept $_w"; else _wl="${_wl:+$_wl;}$_w"; fi
  done
  [ -n "$_kept" ] && log "  wakelock_block: never blocked (notification path):$_kept"
  if [ -z "$_wl" ]; then
    st wakelock_block skipped "nothing left to block after removing notification wakelocks"
    return
  fi
  for _n in /sys/class/misc/boeffla_wakelock_blocker/wakelock_blocker \
            /sys/devices/virtual/misc/boeffla_wakelock_blocker/wakelock_blocker; do
    if [ -f "$_n" ]; then wn "$_n" "$_wl"; break; fi
  done
  fin wakelock_block "blocked: $_wl${_kept:+; kept for notifications:$_kept}" "kernel has no wakelock blocker (boeffla) support"
}

# ================================================================ ROM helpers

# set_s <feature> <namespace> <key> <value>  (settings, original backed up once)
set_s() {
  if ! grep -q "^$1|settings|$2|$3|" "$HC_ROMBAK" 2>/dev/null; then
    # no backup = no change (settings service not ready)
    _old=$(settings get "$2" "$3" </dev/null 2>/dev/null) || { cnt_fail; return 1; }
    echo "$1|settings|$2|$3|${_old:-null}" >> "$HC_ROMBAK"
  fi
  if settings put "$2" "$3" "$4" </dev/null >/dev/null 2>&1; then cnt_ok; else cnt_fail; fi
}
# set_d <feature> <namespace> <key> <value>  (device_config)
set_d() {
  if ! grep -q "^$1|devcfg|$2|$3|" "$HC_ROMBAK" 2>/dev/null; then
    _old=$(device_config get "$2" "$3" </dev/null 2>/dev/null) || { cnt_fail; return 1; }
    echo "$1|devcfg|$2|$3|${_old:-null}" >> "$HC_ROMBAK"
  fi
  if device_config put "$2" "$3" "$4" </dev/null >/dev/null 2>&1; then cnt_ok; else cnt_fail; fi
}
# rec <feature> <type> <ns> <key> : record a change once
# hc_notify <tag> <text>: notification as the shell user (cmd notification needs a package), root as a fallback
hc_notify() {
  su -lp 2000 -c "cmd notification post -S bigtext -t 'HyperCool' $1 '$2'" </dev/null >/dev/null 2>&1 ||
    cmd notification post -S bigtext -t HyperCool "$1" "$2" </dev/null >/dev/null 2>&1
}
rec() {
  grep -q "^$1|$2|$3|$4|" "$HC_ROMBAK" 2>/dev/null || echo "$1|$2|$3|$4|-" >> "$HC_ROMBAK"
}
has_rec() { grep -q "^$1|$2|$3|$4|" "$HC_ROMBAK" 2>/dev/null; }
# recv <feature> <type> <ns> <key> <original value> : like rec, keeps the original value
recv() {
  grep -q "^$1|$2|$3|$4|" "$HC_ROMBAK" 2>/dev/null || echo "$1|$2|$3|$4|$5" >> "$HC_ROMBAK"
}
# mode word from "cmd appops get" output ("OP: ignore; time=..." -> ignore), default if none
hc_opmode() {
  _om=$(echo "$1" | sed -n 's/.*: *\([a-z][a-z]*\).*/\1/p' | head -n 1)
  case "$_om" in allow|ignore|deny|default|foreground|errored) echo "$_om" ;; *) echo default ;; esac
}

# SoC family for the module description: qcom | mtk | other
hc_soc_type() {
  # the manufacturer prop is the most reliable signal
  case "$(getprop ro.soc.manufacturer)" in
    [Mm]ediatek*|MediaTek*|MTK) echo mtk; return ;;
    QTI|[Qq]ualcomm*) echo qcom; return ;;
  esac
  _sm="$(getprop ro.soc.manufacturer) $(getprop ro.board.platform) $(getprop ro.hardware)"
  if [ -d /sys/class/kgsl/kgsl-3d0 ] || echo "$_sm" | grep -qiE 'qti|qualcomm|qcom|msm|sm[0-9]|sdm|kona|lahaina|taro|kalama|pineapple|parrot|crow|bengal|holi|lito|trinket'; then
    echo qcom
  elif [ -d /proc/ppm ] || [ -d /proc/perfmgr ] || echo "$_sm" | grep -qiE 'mediatek|mt[0-9]'; then
    echo mtk
  else
    echo other
  fi
}
# Qualcomm-only and MediaTek-only paths never run on the other SoC
[ -n "$HC_SOC" ] || HC_SOC=$(hc_soc_type)
on_qcom_ok() { [ "$HC_SOC" != mtk ]; }   # Qualcomm paths: skipped on MediaTek
on_mtk_ok() { [ "$HC_SOC" != qcom ]; }   # MediaTek paths: skipped on Qualcomm
hc_soc_label() {
  case "$(hc_soc_type)" in
    qcom) echo "Device: Qualcomm✓ | MediaTek" ;;
    mtk) echo "Device: Qualcomm | MediaTek✓" ;;
    *) echo "Device: Qualcomm | MediaTek" ;;
  esac
}

pkg_installed() { [ -n "$(pm path "$1" </dev/null 2>/dev/null)" ]; }
pkg_disabled() { pm list packages -d </dev/null 2>/dev/null | grep -qx "package:$1"; }
valid_pkg() { case "$1" in ''|*[!A-Za-z0-9._]*) return 1 ;; esac; return 0; }

# Re-enable/undo packages of feature $1 that are no longer in list $2
prune_pkgs() {
  _pl=",$2,"
  [ -f "$HC_ROMBAK" ] || return 0
  grep "^$1|" "$HC_ROMBAK" | cut -d'|' -f4 | sort -u | while read -r _p; do
    [ "$_p" = "-" ] && continue
    case "$_pl" in *",$_p,"*) ;; *) restore_feature "$1" "$_p"; log "$1: reverted $_p" ;; esac
  done
}

# Disable packages listed in $2 under feature $1 (only records what IT disabled)
apply_pkgs() {
  _feat=$1
  cnt_reset
  prune_pkgs "$_feat" "$2"
  _dis=0; _already=0; _miss=0
  for _p in $(echo "$2" | tr ',' ' '); do
    valid_pkg "$_p" || continue
    if ! pkg_installed "$_p"; then _miss=$((_miss + 1)); continue; fi
    if has_rec "$_feat" pkg - "$_p"; then
      pkg_disabled "$_p" || pm disable-user --user 0 "$_p" </dev/null >/dev/null 2>&1
      if pkg_disabled "$_p"; then _already=$((_already + 1)); cnt_ok; else cnt_fail; log "  $_feat: $_p could not be disabled again"; fi
      continue
    fi
    if pkg_disabled "$_p"; then _already=$((_already + 1)); cnt_ok; continue; fi
    if pm disable-user --user 0 "$_p" </dev/null >/dev/null 2>&1; then
      rec "$_feat" pkg - "$_p"
      _dis=$((_dis + 1)); cnt_ok
    else
      cnt_fail
    fi
  done
  _d="$_dis newly disabled, $_already already disabled, $_miss not installed"
  fin "$_feat" "$_d" "$_d"
}

# ================================================================ ROM: protected apps

# System defaults that must never be restricted
hc_default_apps() {
  _dl=$(cmd telecom get-default-dialer </dev/null 2>/dev/null)
  _sm=$(settings get secure sms_default_application </dev/null 2>/dev/null)
  _im=$(settings get secure default_input_method </dev/null 2>/dev/null | sed 's#/.*##')
  _hm=$(cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME </dev/null 2>/dev/null | grep / | tail -n 1 | sed 's#/.*##')
  for _x in "$_dl" "$_sm" "$_im" "$_hm"; do
    [ -n "$_x" ] && [ "$_x" != "null" ] && printf '%s,' "$_x"
  done
}

f_protect_apps() {
  _list=$(cfg protect_pkgs "")
  if ! on protect_apps; then restore_feature protect_apps; st protect_apps off; return; fi
  cnt_reset
  prune_pkgs protect_apps "$_list"
  _wlout=$(dumpsys deviceidle whitelist </dev/null 2>/dev/null)
  _n=0; _miss=0; _as=0
  for _p in $(echo "$_list" | tr ',' ' '); do
    valid_pkg "$_p" || continue
    if ! pkg_installed "$_p"; then _miss=$((_miss + 1)); continue; fi
    # 1) Doze / battery-optimization whitelist (persistent, recorded only if we added it)
    if ! echo "$_wlout" | grep -q ",$_p,"; then
      if dumpsys deviceidle whitelist +"$_p" </dev/null >/dev/null 2>&1; then rec protect_apps wl - "$_p"; fi
    fi
    # 2) background execution appops
    for _op in RUN_ANY_IN_BACKGROUND RUN_IN_BACKGROUND WAKE_LOCK; do
      _cur=$(cmd appops get "$_p" "$_op" </dev/null 2>/dev/null)
      case "$_cur" in *allow*) ;; *)
        _om=$(hc_opmode "$_cur")
        cmd appops set "$_p" "$_op" allow </dev/null >/dev/null 2>&1 && recv protect_apps appop "$_op" "$_p" "$_om" ;;
      esac
    done
    # 3) HyperOS/MIUI autostart (MIUI app-op 10008) - best effort
    _cur=$(cmd appops get "$_p" 10008 </dev/null 2>&1)
    case "$_cur" in *allow*) _as=$((_as + 1)) ;; *)
      _om=$(hc_opmode "$_cur")
      if cmd appops set "$_p" 10008 allow </dev/null >/dev/null 2>&1; then
        recv protect_apps appop 10008 "$_p" "$_om"; _as=$((_as + 1))
      fi ;;
    esac
    # 4) keep in the ACTIVE standby bucket for this boot; record the old state
    #    (hc_bucket_num maps word forms like "exempted"/"rare" to numbers)
    _ob=$(hc_bucket_num "$(am get-standby-bucket "$_p" </dev/null 2>/dev/null)")
    _oi=$(am get-inactive "$_p" </dev/null 2>/dev/null | sed -n 's/.*Idle=//p' | head -n 1)
    case "$_oi" in true|false) ;; *) _oi="" ;; esac
    if am set-inactive "$_p" false </dev/null >/dev/null 2>&1; then
      [ "$_oi" = true ] && recv protect_apps inactive - "$_p" true
    fi
    if am set-standby-bucket "$_p" active </dev/null >/dev/null 2>&1; then
      [ -n "$_ob" ] && [ "$_ob" != 10 ] && recv protect_apps bucket - "$_p" "$_ob"
    fi
    case "$(cmd appops get "$_p" RUN_ANY_IN_BACKGROUND </dev/null 2>/dev/null)" in
      *allow*) _n=$((_n + 1)); cnt_ok ;;
      *) cnt_fail; log "  protect_apps: $_p background permission not confirmed" ;;
    esac
  done
  _d="$_n protected (Doze whitelist + background + autostart $_as), $_miss not installed"
  fin protect_apps "$_d" "$_d"
}

# is <pkg> protected (user list + system defaults)?
hc_is_protected() {
  case ",$HC_PROTECTED," in *",$1,"*) return 0 ;; esac
  return 1
}

f_app_bucket() {
  _lvl=$(num app_bucket 0)
  if [ "$_lvl" = 0 ]; then restore_feature app_bucket; st app_bucket off; return; fi
  case "$_lvl" in 1) _b=rare ;; *) _b=restricted ;; esac
  _sdk=$(getprop ro.build.version.sdk)
  [ "$_b" = restricted ] && [ "${_sdk:-0}" -lt 31 ] && _b=rare
  HC_PROTECTED="$(hc_default_apps)$(hc_bound_apps)$(on protect_apps && cfg protect_pkgs ""),$HC_BGB_NEVER"
  case "$_b" in rare) _bn=40 ;; *) _bn=45 ;; esac
  _bgb=""; on bg_block && _bgb=$(cfg bg_block_pkgs "")
  _all=$(am get-standby-bucket </dev/null 2>/dev/null)
  cnt_reset
  _c=0; _sk=0; _nsp=0; _nsb=0; _nsa=0; _nal=0
  for _p in $(pm list packages -3 </dev/null 2>/dev/null | cut -d: -f2); do
    valid_pkg "$_p" || continue
    if hc_is_protected "$_p"; then
      has_rec app_bucket bucket - "$_p" && restore_feature app_bucket "$_p"
      _sk=$((_sk + 1)); _nsp=$((_nsp + 1)); continue
    fi
    # handled by "Block background apps"
    case ",$_bgb," in *",$_p,"*) has_rec app_bucket bucket - "$_p" && restore_feature app_bucket "$_p"; _sk=$((_sk + 1)); _nsb=$((_nsb + 1)); continue ;; esac
    _cur=$(echo "$_all" | sed -n "s/^$_p: *//p" | head -n 1 | tr -d '[:space:]')
    # 5 exempted, 10 active: leave alone; already at target: nothing to do
    case "$_cur" in 5|10|active|ACTIVE|exempted|EXEMPTED) _sk=$((_sk + 1)); _nsa=$((_nsa + 1)); continue ;; esac
    # already there (set by Android or by you): not recorded, so turning off leaves it alone
    if [ "$_cur" = "$_bn" ]; then _nal=$((_nal + 1)); cnt_ok; continue; fi
    if am set-standby-bucket "$_p" "$_b" </dev/null >/dev/null 2>&1; then
      recv app_bucket bucket - "$_p" "$_cur"; _c=$((_c + 1)); cnt_ok
    fi
  done
  _d="$_c apps -> $_b bucket, $_nal already there, $_sk skipped (protected $_nsp, blocked $_nsb, active/exempt $_nsa)"
  fin app_bucket "$_d" "$_d"
}

# ================================================================ ROM: background-blocked apps
# Picked apps get no background execution: Android "Restricted" battery mode
HC_BGB_NEVER="android,com.android.systemui,com.android.phone,com.android.settings,com.google.android.gms,com.google.android.gsf,com.xiaomi.xmsf,com.miui.securitycenter,com.miui.powerkeeper,com.miui.home,me.weishu.kernelsu,com.rifsxd.ksunext,com.topjohnwu.magisk,me.bmax.apatch"
# "Bucket: 10" / "10" / "rare" -> number (empty when unknown)
hc_bucket_num() {
  _bv=$(echo "$1" | tr -d '[:space:]'); _bv=${_bv##*:}
  case "$_bv" in
    active|ACTIVE) echo 10 ;; working_set|WORKING_SET) echo 20 ;; frequent|FREQUENT) echo 30 ;;
    rare|RARE) echo 40 ;; restricted|RESTRICTED) echo 45 ;; exempted|EXEMPTED) echo 5 ;;
    ''|*[!0-9]*) echo "" ;; *) echo "$_bv" ;;
  esac
}
# packages bound by the system right now (accessibility, notification listeners, always-on VPN)
hc_bound_apps() {
  for _k in enabled_accessibility_services enabled_notification_listeners; do
    settings get secure "$_k" </dev/null 2>/dev/null | tr ':' '\n' | sed -n 's#^\([A-Za-z0-9._]*\)/.*#\1#p'
  done | sort -u | tr '\n' ','
  _vpn=$(settings get secure always_on_vpn_app </dev/null 2>/dev/null)
  [ -n "$_vpn" ] && [ "$_vpn" != null ] && printf '%s,' "$_vpn"
}
f_bg_block() {
  _list=$(cfg bg_block_pkgs "")
  if ! on bg_block || [ -z "$_list" ]; then
    restore_feature bg_block
    if on bg_block; then st bg_block off "no apps picked"; else st bg_block off; fi
    return
  fi
  cnt_reset
  prune_pkgs bg_block "$_list"
  HC_PROTECTED="$(hc_default_apps)$(hc_bound_apps)$(on protect_apps && cfg protect_pkgs ""),$HC_BGB_NEVER"
  _sdk=$(getprop ro.build.version.sdk)
  _wlout=$(dumpsys deviceidle whitelist </dev/null 2>/dev/null)
  _n=0; _sk=0; _miss=0
  for _p in $(echo "$_list" | tr ',' ' '); do
    valid_pkg "$_p" || continue
    if ! pkg_installed "$_p"; then _miss=$((_miss + 1)); continue; fi
    if hc_is_protected "$_p"; then
      restore_feature bg_block "$_p"; _sk=$((_sk + 1)); continue
    fi
    # exact alarms switched off since: give the package back first, the steps below record the rest again
    if [ "$(cfg bg_block_exact 0)" != 1 ] && has_rec bg_block appop SCHEDULE_EXACT_ALARM "$_p"; then
      restore_feature bg_block "$_p"
      _wlout=$(dumpsys deviceidle whitelist </dev/null 2>/dev/null)
    fi
    # protect_apps may have this app: give its values back first, so the block
    # below records the real original and the later protect prune finds nothing
    restore_feature protect_apps "$_p"
    # the protect restore may have removed a Doze whitelist entry: refresh the
    # snapshot, or the block below would record that entry as the "original"
    _wlout=$(dumpsys deviceidle whitelist </dev/null 2>/dev/null)
    # 1) user battery-optimization whitelist entry (system entries are left alone)
    if echo "$_wlout" | grep -q "^user,$_p,"; then
      dumpsys deviceidle whitelist -"$_p" </dev/null >/dev/null 2>&1 && rec bg_block uwl - "$_p"
    fi
    # 2) background execution + wakelocks
    for _op in RUN_ANY_IN_BACKGROUND RUN_IN_BACKGROUND WAKE_LOCK; do
      _cur=$(cmd appops get "$_p" "$_op" </dev/null 2>/dev/null)
      case "$_cur" in *ignore*) ;; *)
        _om=$(hc_opmode "$_cur")
        if cmd appops set "$_p" "$_op" ignore </dev/null >/dev/null 2>&1; then
          recv bg_block appop "$_op" "$_p" "$_om"
        else
          cnt_fail
        fi ;;
      esac
    done
    # 2b) exact alarms (Android 12+), opt-in; clock, calendar and reminder apps never
    if [ "$(cfg bg_block_exact 0)" = 1 ] && [ "${_sdk:-0}" -ge 31 ]; then
      case "$_p" in *clock*|*alarm*|*calendar*|*reminder*|*todo*|*task*) ;; *)
        _cur=$(cmd appops get "$_p" SCHEDULE_EXACT_ALARM </dev/null 2>/dev/null)
        case "$_cur" in *ignore*|*deny*) ;; *)
          _om=$(hc_opmode "$_cur")
          cmd appops set "$_p" SCHEDULE_EXACT_ALARM ignore </dev/null >/dev/null 2>&1 && recv bg_block appop SCHEDULE_EXACT_ALARM "$_p" "$_om" ;;
        esac ;;
      esac
    fi
    # 3) HyperOS/MIUI autostart (MIUI app-op 10008) - best effort
    _cur=$(cmd appops get "$_p" 10008 </dev/null 2>&1)
    case "$_cur" in *ignore*|*deny*) ;; *)
      _om=$(hc_opmode "$_cur")
      cmd appops set "$_p" 10008 ignore </dev/null >/dev/null 2>&1 && recv bg_block appop 10008 "$_p" "$_om" ;;
    esac
    # 4) Restricted standby bucket (Android 12+; Rare on older - RESTRICTED exists only since API 31)
    if [ "${_sdk:-0}" -ge 31 ]; then _b=restricted; else _b=rare; fi
    # app_bucket may have moved it already: give that back first so the real original is recorded
    has_rec app_bucket bucket - "$_p" && restore_feature app_bucket "$_p"
    _ob=$(hc_bucket_num "$(am get-standby-bucket "$_p" </dev/null 2>/dev/null)")
    am set-standby-bucket "$_p" "$_b" </dev/null >/dev/null 2>&1 && recv bg_block bucket - "$_p" "$_ob"
    # 5) stop it now: stays stopped (no alarms/jobs/broadcasts) until opened
    am force-stop "$_p" </dev/null >/dev/null 2>&1
    case "$(cmd appops get "$_p" RUN_ANY_IN_BACKGROUND </dev/null 2>/dev/null)" in
      *ignore*|*deny*) _n=$((_n + 1)); cnt_ok ;;
      *) cnt_fail; log "  bg_block: $_p background block not confirmed" ;;
    esac
  done
  _d="$_n apps blocked in background, $_sk protected skipped, $_miss not installed"
  fin bg_block "$_d" "$_d"
}

# Background data per app: Android's own "Background data" switch (netpolicy restrict-background list).
# Mobile data and metered Wi-Fi only, and only while the app is in the background: an open app (or one
# playing in the foreground) uses data as usual, unmetered Wi-Fi is never touched. Android keeps the
# list across reboots, so each uid HyperCool added is recorded and taken off again by Revert / uninstall
f_bg_data() {
  _list=$(cfg bg_data_pkgs "")
  if ! on bg_data || [ -z "$_list" ]; then
    restore_feature bg_data
    if on bg_data; then st bg_data off "no apps picked"; else st bg_data off; fi
    return
  fi
  _nl=restrict-background-blacklist
  _h=$(cmd netpolicy help </dev/null 2>&1)
  case "$_h" in
    *restrict-background-denylist*) _nl=restrict-background-denylist ;;
    *restrict-background-blacklist*) ;;
    *) st bg_data skipped "this Android has no per-app background data list (cmd netpolicy)"; return ;;
  esac
  cnt_reset
  prune_pkgs bg_data "$_list"
  HC_PROTECTED="$(hc_default_apps)$(hc_bound_apps)$(on protect_apps && cfg protect_pkgs ""),$HC_BGB_NEVER"
  _uids=$(cmd package list packages -U </dev/null 2>/dev/null)
  _cur=" $(cmd netpolicy list "$_nl" </dev/null 2>/dev/null | tr -c '0-9' ' ') "
  _n=0; _al=0; _sk=0; _miss=0
  for _p in $(echo "$_list" | tr ',' ' '); do
    valid_pkg "$_p" || continue
    _u=$(echo "$_uids" | sed -n "s/^package:$_p uid:\([0-9]*\).*/\1/p" | head -n 1)
    if [ -z "$_u" ]; then _miss=$((_miss + 1)); continue; fi
    if hc_is_protected "$_p"; then restore_feature bg_data "$_p"; _sk=$((_sk + 1)); continue; fi
    # system uids (Android, phone, Bluetooth...) are shared by many packages: never
    if [ "$_u" -lt 10000 ]; then _sk=$((_sk + 1)); continue; fi
    # reinstalled under another uid: the old entry goes first
    _ru=$(grep "^bg_data|netbg|[0-9]*|$_p|" "$HC_ROMBAK" 2>/dev/null | cut -d'|' -f3 | head -n 1)
    [ -n "$_ru" ] && [ "$_ru" != "$_u" ] && { restore_feature bg_data "$_p"; _cur=$(echo "$_cur" | sed "s/ $_ru / /"); }
    case "$_cur" in *" $_u "*)
      # on the list already: ours from an earlier boot, or set by you in the app settings (left as it is)
      _al=$((_al + 1)); cnt_ok; continue ;;
    esac
    cmd netpolicy add "$_nl" "$_u" </dev/null >/dev/null 2>&1
    case " $(cmd netpolicy list "$_nl" </dev/null 2>/dev/null | tr -c '0-9' ' ') " in
      *" $_u "*) rec bg_data netbg "$_u" "$_p"; _cur="$_cur$_u "; _n=$((_n + 1)); cnt_ok ;;
      *) cnt_fail; log "  bg_data: $_p ($_u) not taken" ;;
    esac
  done
  _d="$_n apps without background mobile data, $_al already, $_sk protected or system skipped, $_miss not installed"
  fin bg_data "$_d" "$_d"
}

# ================================================================ ROM: HyperOS

f_app_freezer() {
  on app_freezer || { restore_feature app_freezer; st app_freezer off; return; }
  cnt_reset
  set_s app_freezer global cached_apps_freezer enabled
  set_d app_freezer activity_manager_native_boot use_freezer true
  fin app_freezer "cached apps are frozen (0% CPU)"
}

DOZE_MODERATE="light_after_inactive_to=180000,light_pre_idle_to=180000,light_idle_to=900000,light_max_idle_to=1800000,inactive_to=600000,sensing_to=0,locating_to=0,motion_inactive_to=0,idle_after_inactive_to=0,quick_doze_delay_to=60000"
DOZE_AGGRESSIVE="light_after_inactive_to=15000,light_pre_idle_to=30000,light_idle_to=900000,light_max_idle_to=1800000,inactive_to=60000,sensing_to=0,locating_to=0,motion_inactive_to=0,idle_after_inactive_to=0,idle_pending_to=60000,quick_doze_delay_to=15000,idle_to=3600000,max_idle_to=21600000"
DOZE_MAXIMUM="light_after_inactive_to=0,light_pre_idle_to=5000,light_idle_to=3600000,light_max_idle_to=43200000,inactive_to=30000,sensing_to=0,locating_to=0,motion_inactive_to=0,idle_after_inactive_to=0,idle_pending_to=60000,quick_doze_delay_to=5000,idle_to=21600000,max_idle_to=172800000"

f_doze_aggr() {
  _lvl=$(num doze_aggr 0)
  if [ "$_lvl" = 0 ]; then restore_feature doze_aggr; st doze_aggr off; return; fi
  case "$_lvl" in
    1) _c=$DOZE_MODERATE; _nm=moderate ;;
    3) _c=$DOZE_MAXIMUM; _nm=maximum ;;
    4) _c=$(cfg doze_custom "$DOZE_AGGRESSIVE"); _nm=custom ;;
    *) _c=$DOZE_AGGRESSIVE; _nm=aggressive ;;
  esac
  _c=$(echo "$_c" | tr -d ' \t\r')
  # a level change must start from the original values again
  _prev=$(sed -n 's/^doze_aggr|meta|-|level|//p' "$HC_ROMBAK" 2>/dev/null | tail -n 1)
  if [ -n "$_prev" ] && [ "$_prev" != "$_nm:$_c" ]; then restore_feature doze_aggr; fi
  cnt_reset
  for _kv in $(echo "$_c" | tr ',' ' '); do
    _key=${_kv%%=*}; _val=${_kv#*=}
    case "$_key" in ''|*[!a-z_]*) continue ;; esac
    case "$_val" in ''|*[!0-9.]*) continue ;; esac
    if set_d doze_aggr device_idle "$_key" "$_val"; then
      _got=$(device_config get device_idle "$_key" </dev/null 2>/dev/null)
      [ "$_got" = "$_val" ] || { cnt_fail; log "  doze_aggr: $_key reads [$_got] after write, wanted [$_val]"; }
    fi
  done
  # Android <= 11 and some ROMs still read the global string
  if set_s doze_aggr global device_idle_constants "$_c"; then
    _got=$(settings get global device_idle_constants </dev/null 2>/dev/null)
    [ "$_got" = "$_c" ] || { cnt_fail; log "  doze_aggr: device_idle_constants was not stored as written"; }
  fi
  sed -i '/^doze_aggr|meta|/d' "$HC_ROMBAK" 2>/dev/null
  echo "doze_aggr|meta|-|level|$_nm:$_c" >> "$HC_ROMBAK"
  dumpsys deviceidle enable all </dev/null >/dev/null 2>&1
  fin doze_aggr "$_nm profile"
}

f_devcfg_lock() {
  if ! on devcfg_lock; then restore_feature devcfg_lock; st devcfg_lock off; return; fi
  cnt_reset
  if ! grep -q "^devcfg_lock|sync|" "$HC_ROMBAK" 2>/dev/null; then
    _cur=$(device_config get_sync_disabled_for_tests </dev/null 2>/dev/null)
    case "$_cur" in none|persistent|until_reboot) ;; *) _cur=none ;; esac
    echo "devcfg_lock|sync|-|-|$_cur" >> "$HC_ROMBAK"
  fi
  if device_config set_sync_disabled_for_tests persistent </dev/null >/dev/null 2>&1; then cnt_ok; else cnt_fail; fi
  fin devcfg_lock "server flag sync paused (keeps doze/freezer values)"
}

# GMS was removed from the system whitelist earlier (saved by Android in deviceidle.xml)?
hc_gms_unwl() { grep -q 'un-wl n="com.google.android.gms"' /data/system/deviceidle.xml 2>/dev/null; }

f_gms_doze_verify() {
  _g=com.google.android.gms
  if ! on gms_doze; then
    # Android keeps sys-whitelist removals across reboots, so they must be undone explicitly.
    if ! has_rec gms_doze syswl - "$_g" && hc_gms_unwl && \
       [ "$(sed -n 's/^gms_doze=//p' "$HC_DATA/last_applied.conf" 2>/dev/null)" = 1 ]; then
      # removed by an older HyperCool build that did not record it
      dumpsys deviceidle sys-whitelist +"$_g" </dev/null >/dev/null 2>&1
      log "gms_doze: GMS returned to the system Doze whitelist (unrecorded removal)"
    fi
    if restore_feature gms_doze; then
      st gms_doze off
    else
      st gms_doze failed "some Doze whitelist changes could not be restored"
    fi
    return
  fi
  _mounted=none
  _gen=$(find "$MODDIR/system" "$MODDIR/product" "$MODDIR/system_ext" -name '*.xml' 2>/dev/null | head -n 1)
  if [ -n "$_gen" ]; then
    case "$_gen" in
      "$MODDIR"/system/*) _rel=${_gen#"$MODDIR"/system}; _live=/system$_rel ;;
      "$MODDIR"/product/*) _rel=${_gen#"$MODDIR"/product}; _live=/product$_rel ;;
      "$MODDIR"/system_ext/*) _rel=${_gen#"$MODDIR"/system_ext}; _live=/system_ext$_rel ;;
      *) _live="" ;;
    esac
    if [ -n "$_live" ] && [ -f "$_live" ] && \
       ! grep -q "allow-in-power-save package=\"$_g\"" "$_live" 2>/dev/null; then
      _mounted=yes
    else
      _mounted=no
    fi
  fi
  # Removal from the SYSTEM whitelist
  _wlo=$(dumpsys deviceidle whitelist </dev/null 2>/dev/null)
  if echo "$_wlo" | grep -q "^system,$_g,"; then
    dumpsys deviceidle sys-whitelist -"$_g" </dev/null >/dev/null 2>&1 && rec gms_doze syswl - "$_g"
  elif hc_gms_unwl && ! has_rec gms_doze syswl - "$_g"; then
    # already removed (older build of this module): record it so it can be undone
    rec gms_doze syswl - "$_g"
  fi
  # user battery-optimization whitelist: only touched (and recorded) if GMS is in it
  if echo "$_wlo" | grep -q "^user,$_g,"; then
    dumpsys deviceidle whitelist -"$_g" </dev/null >/dev/null 2>&1 && rec gms_doze uwl - "$_g"
  fi
  _wl2=$(dumpsys deviceidle whitelist </dev/null 2>/dev/null)
  if echo "$_wl2" | grep -q "^system,$_g,"; then
    _rt=no
  elif [ -z "$_wl2" ]; then
    # Doze service did not answer: fall back to Android's own saved record
    if hc_gms_unwl || has_rec gms_doze syswl - "$_g"; then _rt=yes; else _rt=no; fi
  else
    _rt=yes
  fi
  if [ "$_rt" = yes ]; then
    case "$_mounted" in
      yes) _d="overlay mounted + removed from the system whitelist" ;;
      *) _d="removed from the system Doze whitelist (restored when turned off)" ;;
    esac
    _state=applied
  elif [ "$_mounted" = yes ]; then
    # the overlay is there, but the system whitelist still has GMS: say so instead of "applied"
    _d="overlay mounted, but GMS is still in the system Doze whitelist (the removal was refused)"; _state=partial
  else
    _d="GMS still in the system whitelist (sys-whitelist rejected, overlay not mounted)"; _state=failed
  fi
  sed -i "/^gms_doze=/d" "$HC_STATUS"
  st gms_doze "$_state" "$_d"
}

f_scan_off() {
  on scan_off || { restore_feature scan_off; st scan_off off; return; }
  cnt_reset
  # Android 12+ reads this from the Wi-Fi config store; the legacy global key alone is
  # ignored on some ROMs. Record the original so restore_feature can put it back.
  _ws_orig='?'
  if command -v cmd >/dev/null 2>&1; then
    _ws=$(cmd wifi status </dev/null 2>/dev/null | grep -i -m1 'scanning is')
    case "$_ws" in
      *always*) _ws_orig=on ;;
      *only*) _ws_orig=off ;;
    esac
  fi
  if [ "$_ws_orig" = on ]; then
    recv scan_off cmdwifi - scan "$_ws_orig"
    if cmd wifi set-scan-always-available disabled </dev/null >/dev/null 2>&1; then
      # `cmd wifi` can accept the command and still leave the setting on
      _ws=$(cmd wifi status </dev/null 2>/dev/null | grep -i -m1 'scanning is')
      case "$_ws" in
        *only*) cnt_ok ;;
        *) cnt_fail; log "  scan_off: Wi-Fi scan-always is still on (${_ws:-no status})" ;;
      esac
    else
      cnt_fail
    fi
  fi
  set_s scan_off global wifi_scan_always_enabled 0
  set_s scan_off global ble_scan_always_enabled 0
  set_s scan_off global wifi_scan_throttle_enabled 1
  fin scan_off "Wi-Fi/Bluetooth background scanning off"
}

# loc_throttle - apps in the background get location updates at most every 1 / 2 / 4 h
# (Android's own background location throttle; the AOSP default is 30 min)
f_loc_throttle() {
  case "$(cfg loc_throttle 0)" in 1) _lh=1 ;; 2) _lh=2 ;; 3) _lh=4 ;; *) restore_feature loc_throttle; st loc_throttle off; return ;; esac
  cnt_reset
  _lm=$((_lh * 3600000))
  set_s loc_throttle global location_background_throttle_interval_ms "$_lm"
  set_s loc_throttle global location_background_throttle_proximity_alert_interval_ms "$_lm"
  fin loc_throttle "background apps get location at most every ${_lh} h (foreground apps and navigation unchanged)"
}

f_net_save() {
  on net_save || { restore_feature net_save; st net_save off; return; }
  cnt_reset
  set_s net_save global mobile_data_always_on 0
  set_s net_save global network_recommendations_enabled 0
  set_s net_save global wifi_wakeup_enabled 0
  # Android's default (Wi-Fi power saving while the screen is off): some ROMs and tweaks turn it off
  set_s net_save global wifi_suspend_optimizations_enabled 1
  fin net_save "mobile data no longer kept alive on Wi-Fi, Wi-Fi power saving kept while the screen is off"
}

# alarm_quota - Doze: how many "allow while idle" alarms one app may fire per hour (Android 12+ default 72).
# Clock and calendar alarms (setAlarmClock) are a different kind and are not counted.
f_alarm_quota() {
  _aq=$(cfg alarm_quota 0)
  case "$_aq" in 12|24|36) ;; *) restore_feature alarm_quota; st alarm_quota off; return ;; esac
  [ "$(getprop ro.build.version.sdk)" -ge 31 ] 2>/dev/null || { st alarm_quota skipped "needs Android 12 or newer"; return; }
  cnt_reset
  set_d alarm_quota alarm_manager allow_while_idle_quota "$_aq"
  fin alarm_quota "at most $_aq alarms per app and hour break through Doze (Android default 72)"
}
# drain_monitor - Android 13+ background drain tracker (AppBatteryTracker): an app that drains a lot in
# the background is moved to the restricted bucket by Android itself
f_drain_monitor() {
  on drain_monitor || { restore_feature drain_monitor; st drain_monitor off; return; }
  [ "$(getprop ro.build.version.sdk)" -ge 33 ] 2>/dev/null || { st drain_monitor skipped "needs Android 13 or newer"; return; }
  cnt_reset
  set_d drain_monitor activity_manager bg_current_drain_monitor_enabled true
  set_d drain_monitor activity_manager bg_auto_restrict_abusive_apps true
  fin drain_monitor "Android's background drain monitor on: apps that drain a lot in the background are restricted"
}
# fastpair_off - Google Fast Pair scanning (pop-up for nearby earbuds / watches); pairing in Settings still works
f_fastpair_off() {
  on fastpair_off || { restore_feature fastpair_off; st fastpair_off off; return; }
  pkg_installed com.google.android.gms || { st fastpair_off skipped "no Google Play Services"; return; }
  cnt_reset
  set_s fastpair_off secure fast_pair_scan_enabled 0
  fin fastpair_off "Fast Pair scanning off"
}
# ble_soff - Bluetooth LE scans that apps run with the screen off: same window, twice the interval
# (screen-off low power 512 / 10240 ms -> 512 / 20480, screen-off balanced 183 / 730 -> 183 / 1460)
f_ble_soff() {
  on ble_soff || { restore_feature ble_soff; st ble_soff off; return; }
  [ "$(getprop ro.build.version.sdk)" -ge 33 ] 2>/dev/null || { st ble_soff skipped "needs Android 13 or newer"; return; }
  cnt_reset
  set_d ble_soff bluetooth screen_off_low_power_interval_millis 20480
  set_d ble_soff bluetooth screen_off_balanced_interval_millis 1460
  fin ble_soff "screen-off Bluetooth LE scans run half as often (from the next Bluetooth start)"
}
# apps the keepers and the list clean-ups below never touch (besides protected, default and bound apps)
HC_WL_KEEP="com.google.android.gms,com.google.android.gsf,com.android.vending,com.android.deskclock,com.google.android.deskclock,com.android.calendar,com.google.android.calendar,com.xiaomi.calendar,com.android.phone,com.android.server.telecom,com.google.android.projection.gearhead,com.google.android.wearable.app,com.google.android.apps.wearables.maestro.companion,com.mi.health,com.xiaomi.wearable,com.xiaomi.hm.health,com.samsung.android.app.watchmanager,com.xiaomi.xmsf"
# keepers do not source this file: they read the protected list from protected.list (one package per line)
hc_write_protected() {
  echo "$(hc_default_apps)$(hc_bound_apps)$(on protect_apps && cfg protect_pkgs ""),$HC_BGB_NEVER,$HC_WL_KEEP" |
    tr ',' '\n' | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$' | sort -u > "$HC_DATA/protected.list"
}
# dozewl_clean - apps that put themselves on the "not optimized" list (Doze whitelist, user entries) go back to
# optimized; protected, default, bound and essential apps (clock, calendar, wearables, car, keyboard...) stay
f_dozewl_clean() {
  if ! on dozewl_clean; then restore_feature dozewl_clean; st dozewl_clean off; return; fi
  cnt_reset
  HC_PROTECTED="$(hc_default_apps)$(hc_bound_apps)$(on protect_apps && cfg protect_pkgs ""),$HC_BGB_NEVER,$HC_WL_KEEP"
  _wn=0; _wk=0
  for _p in $(dumpsys deviceidle whitelist </dev/null 2>/dev/null | sed -n 's/^user,\([A-Za-z0-9._]*\),.*/\1/p'); do
    if hc_is_protected "$_p"; then _wk=$((_wk + 1)); continue; fi
    if dumpsys deviceidle whitelist -"$_p" </dev/null >/dev/null 2>&1; then rec dozewl_clean uwl - "$_p"; _wn=$((_wn + 1)); cnt_ok; else cnt_fail; fi
  done
  # nothing to take off the list is not a failure
  if [ "$_wn" = 0 ] && [ "$HC_FAIL" = 0 ]; then st dozewl_clean applied "no app to take off the list ($_wk protected kept)"; return; fi
  fin dozewl_clean "$_wn apps back to battery optimized, $_wk protected kept"
}
# app_hib - Android's own app hibernation (Android 12+) for user apps it marks as never used (bucket 50) and
# that are not running: stopped, no jobs / alarms / push until opened (opening wakes it, Android undoes it)
f_app_hib() {
  if ! on app_hib; then restore_feature app_hib; st app_hib off; return; fi
  [ "$(getprop ro.build.version.sdk)" -ge 31 ] 2>/dev/null || { st app_hib skipped "needs Android 12 or newer"; return; }
  cmd app_hibernation help </dev/null 2>&1 | grep -q set-state || { st app_hib skipped "no app_hibernation service"; return; }
  [ "$(device_config get app_hibernation app_hibernation_enabled </dev/null 2>/dev/null)" = false ] && { st app_hib skipped "app hibernation is turned off on this ROM"; return; }
  cnt_reset
  HC_PROTECTED="$(hc_default_apps)$(hc_bound_apps)$(on protect_apps && cfg protect_pkgs ""),$HC_BGB_NEVER,$HC_WL_KEEP"
  # apps opened since: Android woke them up, so their records go (nothing left to undo)
  if [ -f "$HC_ROMBAK" ]; then
    for _p in $(grep '^app_hib|hib|' "$HC_ROMBAK" | cut -d'|' -f4); do
      case "$(cmd app_hibernation get-state "$_p" </dev/null 2>/dev/null)" in *true*) ;; *)
        grep -v "^app_hib|hib|-|$_p|" "$HC_ROMBAK" > "$HC_ROMBAK.t" && mv -f "$HC_ROMBAK.t" "$HC_ROMBAK" ;;
      esac
    done
  fi
  _hn=0
  _u3=" $(pm list packages -3 </dev/null 2>/dev/null | sed -n 's/^package://p' | tr '\n' ' ') "
  # "am get-standby-bucket" without a package lists every app: "<pkg>: <bucket>"; 50 = never used
  for _l in $(am get-standby-bucket </dev/null 2>/dev/null | tr -d ' \r' | grep ':50$'); do
    _p=${_l%%:*}
    case "$_u3" in *" $_p "*) ;; *) continue ;; esac
    hc_is_protected "$_p" && continue
    pidof "$_p" >/dev/null 2>&1 && continue
    case "$(cmd app_hibernation get-state "$_p" </dev/null 2>/dev/null)" in *true*) continue ;; esac
    if cmd app_hibernation set-state "$_p" true </dev/null >/dev/null 2>&1; then rec app_hib hib - "$_p"; _hn=$((_hn + 1)); cnt_ok; else cnt_fail; fi
  done
  _ht=$(grep -c '^app_hib|hib|' "$HC_ROMBAK" 2>/dev/null)
  if [ "$HC_OK" = 0 ] && [ "$HC_FAIL" = 0 ]; then st app_hib applied "no never-used app to hibernate now (${_ht:-0} hibernated by HyperCool)"; return; fi
  fin app_hib "$_hn never-used apps hibernated now, ${_ht:-0} in total until opened"
}

f_standby() {
  on standby || { restore_feature standby; st standby off; return; }
  cnt_reset
  set_s standby global app_standby_enabled 1
  set_s standby global adaptive_battery_management_enabled 1
  set_s standby global forced_app_standby_enabled 1
  set_s standby global app_auto_restriction_enabled 1
  fin standby "App Standby buckets & auto restriction enforced"
}

f_stats_reduce() {
  on stats_reduce || { restore_feature stats_reduce; st stats_reduce off; return; }
  cnt_reset
  set_s stats_reduce global battery_stats_constants "track_cpu_times_by_proc_state=false,track_cpu_active_cluster_time=false,read_binary_cpu_time=false,kernel_uid_readers_throttle_time=2000,external_stats_collection_rate_limit_ms=1200000,battery_level_collection_delay_ms=600000,procstate_change_collection_delay_ms=120000"
  set_s stats_reduce global binder_calls_stats "sampling_interval=600000000,detailed_tracking=disable,enabled=false,upload_data=false"
  set_s stats_reduce global looper_stats "enabled=false"
  set_d stats_reduce interaction_jank_monitor enabled false
  set_d stats_reduce activity_manager disable_app_profiler_pss_profiling true
  # activity / foreground-service start logs and the disk stats job
  for _k in activity_starts_logging_enabled foreground_service_starts_logging_enabled enable_diskstats_logging; do
    set_s stats_reduce global "$_k" 0
  done
  fin stats_reduce "less stats collection, jank monitor & PSS profiling off, app start and disk stats logging off"
}

f_tracking_off() {
  on tracking_off || { restore_feature tracking_off; st tracking_off off; return; }
  cnt_reset
  for _k in network_watchlist_enabled tron_enabled gmscorestat_enabled clearcut_enabled \
            analytics_enabled uploading_enabled ga_collection_enabled; do
    set_s tracking_off global "$_k" 0
  done
  set_s tracking_off global limit_ad_tracking 1
  fin tracking_off "telemetry/upload switches written (only apps and ROM parts that read them react)"
}

# Fixed list: Xiaomi analytics / ad services and preinstalled Facebook stubs only
HC_DEBLOAT_PKGS="com.miui.analytics,com.miui.daemon,com.miui.bugreport,com.miui.msa.global,com.miui.systemAdSolution,com.facebook.appmanager,com.facebook.services,com.facebook.system"
f_debloat() {
  if ! on debloat; then restore_feature debloat; st debloat off; return; fi
  apply_pkgs debloat "$HC_DEBLOAT_PKGS"
}

# Disable apps (user-picked, system apps allowed)
HC_DIS_NEVER=" android com.android.systemui com.android.phone com.android.settings com.android.shell com.android.server.telecom com.android.bluetooth com.android.nfc com.android.se com.android.keychain com.android.externalstorage com.android.location.fused com.android.inputdevices com.android.permissioncontroller com.google.android.permissioncontroller com.android.packageinstaller com.google.android.packageinstaller com.android.networkstack com.google.android.networkstack com.android.networkstack.tethering com.google.android.networkstack.tethering com.android.webview com.google.android.webview com.android.certinstaller com.android.wifi.resources com.lbe.security.miui com.miui.securitycenter com.miui.securitycore com.miui.rom com.miui.core com.miui.system com.xiaomi.misettings me.weishu.kernelsu com.rifsxd.ksunext com.sukisu.ultra com.topjohnwu.magisk me.bmax.apatch io.github.a13e300.ksuwebui com.dergoogler.mmrl "
hc_dis_never() {
  case "$HC_DIS_NEVER" in *" $1 "*) return 0 ;; esac
  case "$1" in com.android.providers.*|*.ims|*.ims.*|*.imsservice*|*telephony*|*overlay*|*.gms.*|com.google.android.gms|com.google.android.gsf) return 0 ;; esac
  case ",$_dis_def," in *",$1,"*) return 0 ;; esac
  return 1
}
f_app_disable() {
  if ! on app_disable; then restore_feature app_disable; st app_disable off; return; fi
  _dis_def=$(hc_default_apps)
  _dl=""; _dsk=0
  for _p in $(cfg app_disable_pkgs "" | tr ',' ' '); do
    valid_pkg "$_p" || continue
    if hc_dis_never "$_p"; then _dsk=$((_dsk + 1)); log "  app_disable: $_p skipped (needed by the system)"; continue; fi
    _dl="$_dl,$_p"
  done
  apply_pkgs app_disable "${_dl#,}"
  if [ "$_dsk" -gt 0 ]; then
    _ln=$(grep "^app_disable=" "${HC_STATUS_OUT:-$HC_STATUS}" | tail -n 1)
    sed -i '/^app_disable=/d' "${HC_STATUS_OUT:-$HC_STATUS}"
    echo "$_ln; $_dsk protected system package(s) skipped" >> "${HC_STATUS_OUT:-$HC_STATUS}"
  fi
}

f_joyose_off() {
  if ! on joyose_off; then restore_feature joyose_off; st joyose_off off; return; fi
  apply_pkgs joyose_off com.xiaomi.joyose
}

# ================================================================ LONG BATTERY

# Both Android 12+ keys and legacy keys; unknown keys are ignored by the parser.
SAVER_BALANCED="advertise_is_enabled=true,enable_datasaver=false,disable_launch_boost=true,disable_vibration=false,disable_animation=false,soundtrigger_mode=1,defer_full_backup=true,defer_keyvalue_backup=true,enable_firewall=true,location_mode=3,enable_brightness_adjustment=false,force_all_apps_standby=true,force_background_check=true,disable_optional_sensors=true,disable_aod=true,enable_quick_doze=true,enable_night_mode=true,datasaver_disabled=true,launch_boost_disabled=true,vibration_disabled=false,animation_disabled=false,soundtrigger_disabled=true,fullbackup_deferred=true,keyvaluebackup_deferred=true,firewall_disabled=false,gps_mode=3,adjust_brightness_disabled=true,optional_sensors_disabled=true,aod_disabled=true,quick_doze_enabled=true"
SAVER_EXTREME="advertise_is_enabled=true,enable_datasaver=false,disable_launch_boost=true,disable_vibration=false,disable_animation=true,soundtrigger_mode=2,defer_full_backup=true,defer_keyvalue_backup=true,enable_firewall=true,location_mode=2,enable_brightness_adjustment=true,adjust_brightness_factor=0.8,force_all_apps_standby=true,force_background_check=true,disable_optional_sensors=true,disable_aod=true,enable_quick_doze=true,enable_night_mode=true,datasaver_disabled=true,launch_boost_disabled=true,vibration_disabled=false,animation_disabled=true,soundtrigger_disabled=true,fullbackup_deferred=true,keyvaluebackup_deferred=true,firewall_disabled=false,gps_mode=2,adjust_brightness_disabled=false,optional_sensors_disabled=true,aod_disabled=true,quick_doze_enabled=true"

f_saver_policy() {
  _lvl=$(num saver_policy 0)
  if [ "$_lvl" = 0 ]; then restore_feature saver_policy; st saver_policy off; return; fi
  case "$_lvl" in
    2) _c=$SAVER_EXTREME; _nm=extreme ;;
    3) _c=$(cfg saver_constants "$SAVER_BALANCED"); _nm=custom ;;
    *) _c=$SAVER_BALANCED; _nm=balanced ;;
  esac
  case "$_c" in *[!A-Za-z0-9_=.,-]*) _c=$SAVER_BALANCED; _nm="balanced (custom string rejected)" ;; esac
  # vibration and haptics stay on unless asked (Battery Saver would block them, silent mode included)
  if [ "$(cfg saver_vib 0)" = 1 ]; then
    _c=$(echo "$_c" | sed 's/disable_vibration=false/disable_vibration=true/; s/vibration_disabled=false/vibration_disabled=true/')
    _vn=", vibration off too"
  else
    _vn=""
    _c=$(echo "$_c" | sed 's/disable_vibration=true/disable_vibration=false/; s/vibration_disabled=true/vibration_disabled=false/')
  fi
  cnt_reset
  set_s saver_policy global battery_saver_constants "$_c"
  fin saver_policy "$_nm rules while Battery Saver is ON$_vn"
}

f_saver_trigger() {
  _lvl=$(rng saver_trigger 0 5 95)
  [ "$_lvl" = 0 ] && { restore_feature saver_trigger; st saver_trigger off; return; }
  cnt_reset
  set_s saver_trigger global automatic_power_save_mode 0
  set_s saver_trigger global low_power_trigger_level "$_lvl"
  fin saver_trigger "auto Battery Saver at ${_lvl}%"
}

# Dim on Battery Saver: Android's own Battery Saver brightness factor (AOSP DisplayPowerController),
# merged into battery_saver_constants. No keeper: Android switches it with Battery Saver.
hc_bsc_key() { echo "$1" | tr ',' '\n' | grep -vE '^(enable_brightness_adjustment|adjust_brightness_disabled|adjust_brightness_factor)=' | grep -v '^$' | tr '\n' ',' | sed 's/,$//'; }
f_saver_dim() {
  _lvl=$(num saver_dim 0)
  _sp=$(num saver_policy 0)
  # the string saved by saver_dim while Stronger Battery Saver was off is the real ROM original:
  # give it to saver_policy, whose own backup may hold a string that saver_dim had changed
  if [ "$_sp" != 0 ] && grep -q '^saver_policy|settings|global|battery_saver_constants|' "$HC_ROMBAK" 2>/dev/null; then
    _dv=$(awk -F'|' '$1 == "saver_dim" && $4 == "battery_saver_constants" { print $5; exit }' "$HC_ROMBAK")
    if [ -n "$_dv" ]; then
      awk -F'|' -v v="$_dv" 'BEGIN { OFS = "|" }
        $1 == "saver_dim" && $4 == "battery_saver_constants" { next }
        $1 == "saver_policy" && $4 == "battery_saver_constants" { $5 = v }
        { print }' "$HC_ROMBAK" > "$HC_ROMBAK.tmp" && mv -f "$HC_ROMBAK.tmp" "$HC_ROMBAK"
    fi
  fi
  if [ "$_lvl" = 0 ]; then
    [ "$_sp" = 0 ] && restore_feature saver_dim
    st saver_dim off; return
  fi
  case "$_lvl" in 1) _fx=0.9 ;; 2) _fx=0.8 ;; 3) _fx=0.7 ;; *) _fx=0.6 ;; esac
  cnt_reset
  _cur=$(settings get global battery_saver_constants </dev/null 2>/dev/null)
  [ "$_cur" = null ] && _cur=""
  _new=$(hc_bsc_key "$_cur")
  _new="${_new:+$_new,}enable_brightness_adjustment=true,adjust_brightness_disabled=false,adjust_brightness_factor=$_fx"
  if [ "$_sp" != 0 ]; then
    # Stronger Battery Saver owns the backup of this setting
    if settings put global battery_saver_constants "$_new" </dev/null >/dev/null 2>&1; then cnt_ok; else cnt_fail; fi
  else
    set_s saver_dim global battery_saver_constants "$_new"
  fi
  fin saver_dim "screen brightness x$_fx while Battery Saver is ON"
}

# Smart Pixels (crDroid, Resurrection Remix and similar ROMs): turns off part of the AMOLED pixels.
# Only the ROM's own SystemUI can draw it; HyperCool just switches the ROM setting.
hc_has_smartpx() {
  case "$(settings get system smart_pixels_enable </dev/null 2>/dev/null)" in 0|1) return 0 ;; esac
  _apk=$(pm path com.android.systemui </dev/null 2>/dev/null | sed -n 's/^package://p' | head -n 1)
  { [ -f "$_apk" ] && command -v unzip >/dev/null 2>&1; } || return 2
  unzip -p "$_apk" 'classes*.dex' 2>/dev/null | grep -q smart_pixels_enable && return 0
  return 1
}
f_smart_px() {
  _lvl=$(num smart_px 0)
  if [ "$_lvl" = 0 ]; then restore_feature smart_px; st smart_px off; return; fi
  hc_has_smartpx; _h=$?
  if [ "$_h" = 1 ]; then
    restore_feature smart_px
    st smart_px skipped "this ROM has no Smart Pixels (crDroid, Resurrection Remix and similar have it)"; return
  fi
  cnt_reset
  if [ "$_lvl" = 2 ]; then
    set_s smart_px system smart_pixels_enable 1
    _d="Smart Pixels always on"
  else
    restore_feature smart_px smart_pixels_enable
    set_s smart_px system smart_pixels_on_power_save 1
    _d="Smart Pixels on while Battery Saver is ON"
  fi
  [ "$_h" = 2 ] && _d="$_d (could not check the ROM; works only if it has Smart Pixels)"
  fin smart_px "$_d"
  # the setting is written, but without Smart Pixels in the ROM it does nothing
  [ "$_h" = 2 ] && sed -i 's/^smart_px=applied|/smart_px=partial|/' "${HC_STATUS_OUT:-$HC_STATUS}"
}

# hc_near <hz> <mode>... : the mode closest to hz
hc_near() {
  _w=$1; shift; _b=$1
  for _m in "$@"; do
    _d1=$((_m - _w)); _d2=$((_b - _w))
    [ "${_d1#-}" -lt "${_d2#-}" ] && _b=$_m
  done
  echo "$_b"
}
# rr_adapt - adaptive refresh rate: active Hz while touching / pressing a button, idle Hz otherwise
# (Android's own range min..peak; SurfaceFlinger touch / idle timers are set in post-fs-data)
hc_rr_pid() {
  _rq=$(cat "$HC_DATA/rr_watch.pid" 2>/dev/null)
  case "$_rq" in ''|*[!0-9]*) return 1 ;; esac
  grep -q rr_watch "/proc/$_rq/cmdline" 2>/dev/null && echo "$_rq"
}
# rr_app - lower rate for chosen apps: the list goes to rr_app.list, prints the rate (0 = off / nothing to do)
hc_rr_app_prep() {
  rm -f "$HC_DATA/rr_app.list"
  on rr_app || { echo 0; return; }
  echo "$(cfg rr_app_pkgs "")" | tr ',' '\n' | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$' > "$HC_DATA/rr_app.list"
  [ -s "$HC_DATA/rr_app.list" ] || { rm -f "$HC_DATA/rr_app.list"; echo 0; return; }
  [ -r /dev/cpuset/top-app/cgroup.procs ] || { echo 0; return; }
  _ah=$(rng rr_app_hz 60 30 120); [ "$_ah" = 0 ] && _ah=60
  _aml=$(dumpsys display 2>/dev/null | grep -m 1 -i 'supportedModes' | grep -o 'fps=[0-9]*' | cut -d= -f2 | sort -un | tr '\n' ' ' | sed 's/ *$//')
  # shellcheck disable=SC2086
  [ -n "$_aml" ] && _ah=$(hc_near "$_ah" $_aml)
  echo "$_ah"
}
# Adaptive refresh rate right after boot: the keeper is killed at shutdown and leaves the idle rate in the
# settings, so the screen would stay at the idle rate until the apply (boot + apply delay). Started at
# boot_completed with the rates of the last boot (rr_watch.state); f_rr_adapt restarts it with the
# current settings later. Nothing happens without a state of an adaptive keeper from the last boot.
hc_rr_early() {
  on rr_adapt || return 0
  hc_rr_pid >/dev/null && return 0
  _st=$(cat "$HC_DATA/rr_watch.state" 2>/dev/null)
  case "$_st" in *mode=adapt*) ;; *) return 0 ;; esac
  _ea=$(echo "$_st" | sed -n 's/.* active=\([0-9]*\) .*/\1/p')
  _ei=$(echo "$_st" | sed -n 's/.* idle=\([0-9]*\) .*/\1/p')
  _eh=$(echo "$_st" | sed -n 's/.* hold=\([0-9]*\)s.*/\1/p')
  _em=$(echo "$_st" | sed -n 's/.* miui=\([01]\).*/\1/p')
  case "$_ea$_ei$_eh$_em" in ''|*[!0-9]*) return 0 ;; esac
  # 30 Hz idle blanks some panels (POCO X6 Pro): a state from a build before this fix must not bring
  # it back before the boot apply. An explicit 30 in the settings is still kept.
  if [ "$_ei" = 30 ] && [ "$(cfg rr_idle 0)" = 0 ]; then _ei=60; fi
  [ -n "$_ea" ] && [ -n "$_ei" ] && [ -n "$_eh" ] && [ -n "$_em" ] && [ "$_ei" -lt "$_ea" ] || return 0
  command -v getevent >/dev/null 2>&1 && command -v mkfifo >/dev/null 2>&1 || return 0
  nohup sh "$MODDIR/common/rr_watch.sh" "$_ea" "$_ei" "$_eh" "$_em" 0 adapt >/dev/null 2>&1 &
  log "rr_adapt: keeper started at boot with the last boot's rates ($_ea Hz on touch, $_ei Hz idle)"
}
f_rr_adapt() {
  # an old touch-only keeper puts the active rate back when it stops
  if _rq=$(hc_rr_pid); then
    kill "$_rq" 2>/dev/null
    _i=0; while [ "$_i" -lt 5 ] && [ -d "/proc/$_rq" ]; do sleep 1; _i=$((_i + 1)); done
  fi
  rm -f "$HC_DATA/rr_watch.pid" "$HC_DATA/rr_watch.state"
  # ROM rates left by an app-only keeper that was killed while a chosen app was open
  [ -s "$HC_DATA/rr_app.save" ] && sh "$MODDIR/common/rr_watch.sh" restore </dev/null >/dev/null 2>&1
  HC_RRAPP=$(hc_rr_app_prep)
  on rr_adapt || { restore_feature rr_adapt; st rr_adapt off; return; }
  # the peak cap owns the same settings: give them back first so the backup holds the ROM values
  restore_feature refresh_rate
  cnt_reset
  _mx=$(rng rr_active 0 60 165); _mn=$(rng rr_idle 0 1 120)
  _ml=$(dumpsys display 2>/dev/null | grep -m 1 -i 'supportedModes' | grep -o 'fps=[0-9]*' | cut -d= -f2 | sort -un | tr '\n' ' ' | sed 's/ *$//')
  if [ -n "$_ml" ]; then
    _max_mode=${_ml##* }; _min_mode=${_ml%% *}
    [ "$_mx" = 0 ] && _mx=$_max_mode
    if [ "$_mn" = 0 ]; then
      # Auto idle: the panel minimum, except a 30 Hz minimum. Forcing the panel to 30 Hz blanks the
      # screen on some phones (POCO X6 Pro and other panels with a 30 Hz mode), so take the next
      # panel mode up; 30 Hz stays available as an explicit choice.
      if [ "$_min_mode" = 30 ]; then
        _mn=$_min_mode
        # shellcheck disable=SC2086
        for _m in $_ml; do
          [ "$_m" -gt 30 ] && { _mn=$_m; break; }
        done
      else
        _mn=$_min_mode
      fi
    fi
    # shellcheck disable=SC2086
    _mx=$(hc_near "$_mx" $_ml); _mn=$(hc_near "$_mn" $_ml)
  else
    [ "$_mx" = 0 ] && _mx=90
    [ "$_mn" = 0 ] && _mn=60
  fi
  if [ "$_mn" -ge "$_mx" ]; then
    restore_feature rr_adapt
    st rr_adapt skipped "idle rate must be lower than the active rate (panel modes: ${_ml:-unknown})"
    return
  fi
  set_s rr_adapt system peak_refresh_rate "$_mx.0"
  set_s rr_adapt system min_refresh_rate "$_mn.0"
  # HyperOS / MIUI: the refresh limit comes from secure miui_refresh_rate, not peak_refresh_rate
  _mi=0
  case "$(settings get secure miui_refresh_rate </dev/null 2>/dev/null)" in
    ''|null) ;;
    *) _mi=1; set_s rr_adapt secure miui_refresh_rate "$_mx" ;;
  esac
  _rp=$(cat "$HC_DATA/.rr_props" 2>/dev/null)
  _rd="${_mx} Hz on touch, ${_mn} Hz when idle"
  # active rate only while touching: small keeper, idle rate again rr_hold s (1-5) after the last touch
  _rh=$(rng rr_hold 1 1 5); [ "$_rh" = 0 ] && _rh=1
  if command -v getevent >/dev/null 2>&1 && command -v mkfifo >/dev/null 2>&1; then
    nohup sh "$MODDIR/common/rr_watch.sh" "$_mx" "$_mn" "$_rh" "$_mi" "${HC_RRAPP:-0}" adapt >/dev/null 2>&1 &
    _i=0; while [ "$_i" -lt 5 ] && ! hc_rr_pid >/dev/null; do sleep 1; _i=$((_i + 1)); done
  fi
  if _rq=$(hc_rr_pid); then
    _rd="$_rd, touch only: screen changes stay at ${_mn} Hz, back ${_rh} s after the last touch$([ "$_mi" = 1 ] && echo ", via miui_refresh_rate") (keeper pid $_rq)"
  else
    _rd="$_rd, touch-only keeper did not start ($(cat "$HC_DATA/rr_watch.state" 2>/dev/null || echo "no getevent")), Android decides instead"
  fi
  fin rr_adapt "$_rd$([ "${_rp:-0}" -gt 0 ] && echo ", touch timer 500 ms, idle timer 1 s")${_ml:+ (panel modes: $_ml)}"
  # the touch-only part is the point of this feature: without the keeper only the rate range is set
  if [ -z "$(hc_rr_pid)" ]; then sed -i 's/^rr_adapt=applied|/rr_adapt=partial|/' "${HC_STATUS_OUT:-$HC_STATUS}"; fi
}

# heat_guard - common/heat_watch.sh: battery at or above heat_guard_temp C lowers the
# big / prime core limit to heat_guard_cpu % and the refresh rate to heat_guard_rr Hz (0 = leave it);
# both go back 3 C below the limit. Default off.
hc_heat_pid() {
  _hq=$(cat "$HC_DATA/heat_watch.pid" 2>/dev/null)
  case "$_hq" in ''|*[!0-9]*) return 1 ;; esac
  grep -q heat_watch "/proc/$_hq/cmdline" 2>/dev/null && echo "$_hq"
}
f_heat_guard() {
  # an old keeper puts its limits back when it stops
  if _hq=$(hc_heat_pid); then
    kill "$_hq" 2>/dev/null
    _i=0; while [ "$_i" -lt 5 ] && [ -d "/proc/$_hq" ]; do sleep 1; _i=$((_i + 1)); done
  fi
  rm -f "$HC_DATA/heat_watch.pid" "$HC_DATA/heat.rr"
  # leftovers of a keeper that was killed while hot (refresh settings survive a reboot)
  { [ -s "$HC_DATA/heat.save" ] || [ -s "$HC_DATA/heat_bg.save" ]; } && sh "$MODDIR/common/heat_watch.sh" restore </dev/null >/dev/null 2>&1
  on heat_guard || { st heat_guard off; return; }
  _tn=/sys/class/power_supply/battery/temp
  _tv=$(cat "$_tn" 2>/dev/null)
  _tbad=0
  case "$_tv" in
    ''|-) _tbad=1 ;;
    *) case "${_tv#-}" in *[!0-9]*) _tbad=1 ;; esac ;;
  esac
  if [ "$_tbad" = 1 ]; then
    st heat_guard skipped "battery temperature not readable (${_tv:-empty} at $_tn)"
    return
  fi
  _ht=$(rng heat_guard_temp 42 38 50); [ "$_ht" = 0 ] && _ht=42
  _hc=$(rng heat_guard_cpu 70 40 95); [ "$_hc" = 0 ] && _hc=70
  _hr=$(rng heat_guard_rr 60 0 165)
  if [ "$_hr" -gt 0 ]; then
    _ml=$(dumpsys display 2>/dev/null | grep -m 1 -i 'supportedModes' | grep -o 'fps=[0-9]*' | cut -d= -f2 | sort -un | tr '\n' ' ' | sed 's/ *$//')
    # shellcheck disable=SC2086
    if [ -n "$_ml" ]; then _hr=$(hc_near "$_hr" $_ml); else _hr=60; fi
  fi
  _mi=0
  case "$(settings get secure miui_refresh_rate </dev/null 2>/dev/null)" in ''|null) ;; *) _mi=1 ;; esac
  _cp=$(num cpu_cap 0); case "$_cp" in 1) _cp=95 ;; 2) _cp=88 ;; 3) _cp=80 ;; esac
  { [ "$_cp" -lt 40 ] || [ "$_cp" -ge 100 ]; } && _cp=0
  _hxb=$(cfg heat_guard_bg 0); [ "$_hxb" = 1 ] || _hxb=0
  _hxd=$(cfg heat_guard_dex 1); [ "$_hxd" = 0 ] || _hxd=1
  _hxs=$(cfg heat_guard_saver 0); [ "$_hxs" = 1 ] || _hxs=0
  nohup sh "$MODDIR/common/heat_watch.sh" "$((_ht * 10))" "$_hc" "$_hr" "$_mi" "$_cp" "${HC_NRH:-0}" "$_hxb" "$_hxd" "$_hxs" >/dev/null 2>&1 &
  _i=0; while [ "$_i" -lt 5 ] && ! hc_heat_pid >/dev/null; do sleep 1; _i=$((_i + 1)); done
  if _hq=$(hc_heat_pid); then
    st heat_guard applied "battery at ${_ht} C or more: big cores ${_hc}%$([ "$_hr" -gt 0 ] && echo ", ${_hr} Hz")$([ "${HC_NRH:-0}" = 1 ] && echo ", 5G off")$([ "$_hxb" = 1 ] && echo ", busiest background apps held")$([ "$_hxd" = 1 ] && echo ", app optimizing stopped on the charger")$([ "$_hxs" = 1 ] && echo ", Battery Saver with the screen off"); back at $((_ht - 3)) C (keeper pid $_hq)"
  else
    st heat_guard failed "keeper did not start"
  fi
}

# nr_off - 5G off (common/nr.sh): during screen-off (screen-off keeper) and / or while Heat guard
# holds the phone cool (Heat guard keeper). f_nr_off runs before both keepers start, f_nr_off_status after.
HC_NRS=0; HC_NRH=0; HC_NRMIN=5
f_nr_off() {
  HC_NRS=0; HC_NRH=0
  # wishes of keepers from before this boot are void; 5G left off by a keeper that was killed goes back
  rm -f "$HC_DATA"/nr.want.* "$HC_DATA/nr.applied" "$HC_DATA/nr.unsup"
  rm -rf "$HC_DATA/nr.lock"
  _nl=0
  if [ -f "$MODDIR/common/nr.sh" ]; then
    # shellcheck source=/dev/null
    . "$MODDIR/common/nr.sh" && _nl=1
    if [ -s "$NRSAVE" ]; then
      if nr_sync; then log "nr_off: 5G put back (left off by a keeper that stopped)"; else log "nr_off: 5G not put back yet (call / tethering or not accepted), kept for a retry"; fi
    fi
  fi
  on nr_off || { st nr_off off; return; }
  [ "$_nl" = 1 ] || { st nr_off skipped "nr.sh missing"; return; }
  _sdk=$(getprop ro.build.version.sdk)
  [ "${_sdk:-0}" -ge 31 ] || { st nr_off skipped "needs Android 12 or newer (allowed network types)"; return; }
  _nok=""; _n5=""
  for _sl in 0 1; do
    _nv=$(nr_get "$_sl") || continue
    _nok="$_nok $_sl"
    [ $((_nv & NRBIT)) -ne 0 ] && _n5="$_n5 $_sl"
  done
  [ -n "$_nok" ] || { st nr_off skipped "no SIM network type readable (cmd phone get-allowed-network-types-for-users)"; return; }
  HC_NRS=$(cfg nr_off_soff 1); [ "$HC_NRS" = 1 ] || HC_NRS=0
  HC_NRH=$(cfg nr_off_heat 0); [ "$HC_NRH" = 1 ] || HC_NRH=0
  HC_NRMIN=$(rng nr_off_min 5 1 60); [ "$HC_NRMIN" = 0 ] && HC_NRMIN=5
  [ "$HC_NRS" = 0 ] && [ "$HC_NRH" = 0 ] && st nr_off skipped "neither 'during screen-off' nor 'while Heat guard is cooling' is ticked"
  NR_SLOTS=$_nok; NR_5G=$_n5
  return 0
}
f_nr_off_status() {
  on nr_off || return 0
  [ "$HC_NRS" = 0 ] && [ "$HC_NRH" = 0 ] && return 0
  _nw=""; _nx=""
  if [ "$HC_NRS" = 1 ]; then
    if _sp=$(hc_soff_pid); then _nw="after ${HC_NRMIN} min of screen-off until the screen turns on (screen-off keeper pid $_sp)"; else _nx="screen-off keeper did not start"; fi
  fi
  if [ "$HC_NRH" = 1 ]; then
    if ! on heat_guard; then _nx="${_nx:+$_nx; }'while Heat guard is cooling' needs Heat guard on"
    elif _hq=$(hc_heat_pid); then _nw="${_nw:+$_nw; }while Heat guard holds the phone cool (keeper pid $_hq)"
    else _nx="${_nx:+$_nx; }Heat guard keeper not running"; fi
  fi
  _nsim="SIM slot$(echo "$NR_SLOTS" | grep -q ' .* ' && echo s)${NR_SLOTS}"
  [ -n "$NR_5G" ] || _nsim="$_nsim, 5G is not allowed there now (nothing to switch until you pick 5G again)"
  if [ -n "$_nw" ]; then
    st nr_off "$([ -n "$_nx" ] && echo partial || echo applied)" "5G off (4G kept) $_nw; not during a call or tethering; $_nsim${_nx:+; $_nx}"
  else
    st nr_off failed "${_nx:-no trigger running}"
  fi
}

# Battery Saver / Data Saver / buckets left by keepers of the last boot (night saver, low-battery mode,
# Heat guard): put back before the keepers start again
hc_saver_boot() {
  [ -f "$MODDIR/common/saver.sh" ] || return 0
  # shellcheck source=/dev/null
  . "$MODDIR/common/saver.sh"
  low_release >/dev/null 2>&1
  saver_reset
}

# battery keeper - common/bat_watch.sh, one keeper for three features:
# chg_pause (charging switch off while hot / at a level), bat_hist (history for Home) and temp_warn
hc_bat_pid() {
  _bq=$(cat "$HC_DATA/bat_watch.pid" 2>/dev/null)
  case "$_bq" in ''|*[!0-9]*) return 1 ;; esac
  grep -q bat_watch "/proc/$_bq/cmdline" 2>/dev/null && echo "$_bq"
}
# stop it now: TERM runs its trap only after the sleep it is in, so the sleep is stopped too
hc_bat_stop() {
  rm -f "$HC_DATA/bat_watch.state"
  _bq=$(hc_bat_pid) || return 0
  kill "$_bq" 2>/dev/null
  for _ck in /proc/[0-9]*; do
    [ "$(awk '/^PPid:/{print $2}' "$_ck/status" 2>/dev/null)" = "$_bq" ] && kill "${_ck##*/}" 2>/dev/null
  done
  _i=0; while [ "$_i" -lt 5 ] && [ -d "/proc/$_bq" ]; do sleep 1; _i=$((_i + 1)); done
  [ -d "/proc/$_bq" ] && kill -9 "$_bq" 2>/dev/null
  rm -f "$HC_DATA/bat_watch.pid"
}
# charging switches of this kernel for chg_pause_how (auto | bypass | cut), "kind:node" list
hc_batp_nodes() {
  for _e in bypass:/sys/class/power_supply/battery/charging_enabled bypass:/sys/class/power_supply/battery/battery_charging_enabled \
            bypass:/sys/class/qcom-battery/battery_charging_enabled bypass:/sys/devices/platform/charger/bypass_charger \
            bypass:/proc/mtk_battery_cmd/current_cmd bypass:/sys/class/qcom-battery/charging_enabled bypass:/sys/class/xm_power/charger/smart_charge/smart_night bypass:/sys/class/qcom-battery/smart_chg bypass:/sys/class/qcom-battery/night_charging \
            bypass:/sys/class/power_supply/battery/charge_enabled bypass:/sys/class/power_supply/battery/charge_disable \
            bypass:/sys/class/power_supply/battery_ext/smart_charging_interruption bypass:/sys/class/power_supply/battery/mmi_charging_enable \
            bypass:/sys/class/power_supply/battery/op_disable_charge bypass:/sys/devices/platform/mt-battery/disable_charger \
            bypass:/sys/class/power_supply/ac/charging_enabled bypass:/sys/class/power_supply/dc/charging_enabled \
            bypass:/sys/class/power_supply/battery/batt_slate_mode bypass:/sys/class/power_supply/battery/stop_charge \
            bypass:/sys/class/power_supply/battery/device/Charging_Enable bypass:/sys/class/power_supply/chargalg/disable_charging \
            bypass:/sys/class/power_supply/bq2589x_charger/enable_charging bypass:/sys/class/power_supply/charge_data/enable_charger \
            bypass:/sys/class/hw_power/charger/charge_data/enable_charger bypass:/sys/devices/platform/huawei_charger/enable_charger \
            bypass:/sys/class/oplus_chg/battery/mmi_charging_enable bypass:/sys/devices/virtual/oplus_chg/battery/mmi_charging_enable \
            bypass:/sys/devices/platform/soc/soc:oplus,chg_intf/oplus_chg/battery/mmi_charging_enable \
            bypass:/sys/devices/platform/soc/soc:oplus,chg_intf/oplus_chg/battery/chg_enable \
            bypass:/sys/devices/platform/soc/soc:google,charger/charge_disable bypass:/sys/kernel/nubia_charge/charger_bypass \
            bypass:/sys/devices/platform/lge-unified-nodes/charging_enable bypass:/sys/devices/platform/charger/tran_aichg_disable_charger \
            bypass:/sys/devices/platform/battery/CCIChargerSwitch bypass:/proc/smb1357_disable_chrg \
            bypass:/sys/class/power_supply/battery/charge_behaviour bypass:/sys/class/power_supply/battery/charging_state \
            bypass:/sys/class/power_supply/battery/charger_control bypass:/sys/class/power_supply/battery/disable_charging \
            bypass:/sys/class/power_supply/battery/enable_charging bypass:/sys/class/power_supply/battery/ChargerEnable \
            bypass:/sys/devices/platform/battery/ChargerEnable bypass:/sys/devices/platform/battery/Charging_Enable bypass:/proc/driver/charger_limit_enable bypass:/sys/class/oplus_chg/battery/charging_enable bypass:/sys/class/power_supply/battery/hmt_ta_charge \
            bypass:/sys/class/power_supply/battery/bd_trickle_cnt bypass:/sys/class/power_supply/battery/restricted_charging \
            bypass:/sys/class/qcom-battery/batt_protect_en bypass:/sys/class/battchg_ext/charge_disable \
            bypass:/sys/class/asuslib/charger_limit_en bypass:/sys/devices/platform/lge-unified-nodes/charging_completed \
            bypass:/sys/kernel/debug/google_charger/chg_suspend bypass:/sys/module/qpnp_adaptive_charge/parameters/blocking \
            bypass:/sys/class/power_supply/maxfg/offmode_charger bypass:/sys/class/power_supply/idt/pin_enabled \
            $(for _g in /sys/module/pm*_charger/parameters/disabled /sys/class/power_supply/battery/device/*stop_charging; do [ -e "$_g" ] && printf 'bypass:%s ' "$_g"; done) \
            cut:/sys/class/asuslib/charging_suspend_en cut:/sys/kernel/debug/google_charger/input_suspend \
            cut:/sys/class/power_supply/battery/input_suspend \
            limit:/sys/class/power_supply/battery/constant_charge_current limit:/sys/class/power_supply/battery/fast_charge_current \
            limit:/sys/class/power_supply/battery/thermal_input_current limit:/sys/class/power_supply/battery/charge_control_limit \
            limit:/sys/class/power_supply/charger/charge_control_limit limit:/sys/class/power_supply/battery/system_temp_level \
            limit:/sys/class/power_supply/battery/siop_level \
            reg:/sys/class/qcom-battery/mtbf_current \
            cut:/sys/class/qcom-battery/input_suspend cut:/proc/mtk_battery_cmd/en_power_path \
            cut:/sys/class/power_supply/battery/battery_input_suspend \
            cut:/sys/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,battery_charger/force_charger_suspend \
            cut:/sys/class/battchg_ext/input_suspend cut:/sys/class/power_supply/main/input_suspend \
            cut:/sys/class/power_supply/usb/input_suspend \
            cut:/sys/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:mmi,qti-glink-charger/force_usb_suspend; do
    # bypass = a switch or a charge current limit (the charger keeps powering the phone)
    case "$1:${_e%%:*}" in auto:*|bypass:bypass|bypass:limit|bypass:reg|limit:limit|limit:reg|cut:cut) ;; *) continue ;; esac
    [ -e "${_e#*:}" ] && printf '%s ' "${_e#*:}" | sed 's#^/sys/class/##; s#^/proc/##'
  done
}
f_bat_watch() {
  hc_bat_stop
  # a pause left by a keeper that was killed (the node is back to normal after a reboot anyway)
  hc_batp_release >/dev/null 2>&1
  _bp=0; _bh=0; _bw=0; _pt=0; _pl=0; _bwt=45; _how=auto; _bd=""
  _tv=$(cat /sys/class/power_supply/battery/temp 2>/dev/null)
  _tok=1; case "$_tv" in ''|-) _tok=0 ;; *) case "${_tv#-}" in *[!0-9]*) _tok=0 ;; esac ;; esac
  if on chg_pause; then
    _pt=$(rng chg_pause_temp 45 36 48); _pl=$(rng chg_pause_level 0 50 95)
    _how=$(cfg chg_pause_how auto); case "$_how" in auto|bypass|limit|cut) ;; *) _how=auto ;; esac
    [ "$_tok" = 0 ] && _pt=0
    _nl=$(hc_batp_nodes "$_how")
    # bypass while gaming: its own list, else the games of Game battery mode (its list, or every installed game)
    _bg=0; _bgs=1; rm -f "$HC_DATA/batp.games"
    if [ "$(cfg chg_pause_game 0)" = 1 ]; then
      _bgs=$(cfg chg_pause_game_screen 1); [ "$_bgs" = 0 ] || _bgs=1
      if [ "$_how" = cut ]; then
        log "  chg_pause: bypass while gaming needs a switch that keeps the charger on, not Cut"
      else
        _gp=$(cfg chg_pause_game_pkgs "" | tr -d ' \r' | tr ',' '\n' | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$' | sort -u)
        if [ -n "$_gp" ]; then echo "$_gp" > "$HC_DATA/batp.games"; else hc_game_list > "$HC_DATA/batp.games"; fi
        if [ -s "$HC_DATA/batp.games" ]; then _bg=1; else rm -f "$HC_DATA/batp.games"; log "  chg_pause: no game for bypass while gaming"; fi
      fi
    fi
    if [ "$_pt" = 0 ] && [ "$_pl" = 0 ] && [ "$_bg" = 0 ]; then
      st chg_pause skipped "$([ "$_tok" = 0 ] && echo "battery temperature not readable and no level or game chosen" || echo "no temperature, level or game chosen")"
    elif [ -z "$_nl" ]; then
      st chg_pause skipped "no charging switch on this kernel$([ "$_how" != auto ] && echo " for $_how")"
    else
      _bp=1
    fi
  else
    st chg_pause off
  fi
  on bat_hist && _bh=1
  on bat_hist || st bat_hist off
  if on temp_warn; then
    if [ "$_tok" = 1 ]; then _bw=1; _bwt=$(rng temp_warn_temp 45 40 52); [ "$_bwt" = 0 ] && _bwt=45
    else st temp_warn skipped "battery temperature not readable (${_tv:-empty})"; fi
  else
    st temp_warn off
  fi
  # low-battery mode and night saver (common/saver.sh)
  _lbo=0; _lbt=20; _lbs=""
  if on low_bat; then
    _lbt=$(cfg low_bat_level 20); case "$_lbt" in 20|25|30) ;; *) _lbt=20 ;; esac
    for _k in 1 2 3 4; do [ "$(cfg "low_bat_s$_k" 1)" = 0 ] || _lbs="$_lbs$_k"; done
    if [ -n "$_lbs" ]; then _lbo=1; else st low_bat skipped "no stage ticked"; fi
  else
    st low_bat off
  fi
  _nsv=0
  if on night_saver; then
    _nf=$(rng night_saver_from 23 0 23); _nt=$(rng night_saver_to 7 0 23)
    # "08" written by hand would be octal to printf
    _nf=$(echo "$_nf" | sed 's/^0*//'); _nf=${_nf:-0}; _nt=$(echo "$_nt" | sed 's/^0*//'); _nt=${_nt:-0}
    if [ "$_nf" = "$_nt" ]; then st night_saver skipped "start and end are the same hour"
    else _nsv=$(printf '%02d00-%02d00' "$_nf" "$_nt"); fi
  else
    st night_saver off
  fi
  # Cooler charging: its level is held by this keeper while a charger is connected
  _ccl=0; { [ -s "$HC_DATA/charge_cool.level" ] || [ -s "$HC_DATA/charge_cool.ma" ]; } && _ccl=1
  [ "$_bp$_bh$_bw$_lbo$_ccl" = 00000 ] && [ "$_nsv" = 0 ] && return 0
  _bwc=$(cfg temp_warn_cause 1); [ "$_bwc" = 0 ] || _bwc=1
  _bwr=$(cfg temp_warn_rise 0); [ "$_bwr" = 1 ] || _bwr=0
  nohup sh "$MODDIR/common/bat_watch.sh" "$_bp" "$((_pt * 10))" "$_pl" "$_how" "$_bh" "$_bw" "$((_bwt * 10))" "${_bg:-0}" "${_bgs:-1}" "$_bwc" "$_bwr" "$_lbo" "$_lbt" "${_lbs:-1234}" "$_nsv" >/dev/null 2>&1 &
  _i=0; while [ "$_i" -lt 5 ] && ! hc_bat_pid >/dev/null; do sleep 1; _i=$((_i + 1)); done
  if _bq=$(hc_bat_pid); then
    _bd="keeper pid $_bq"
    if [ "$_bp" = 1 ]; then
      _pw=""
      [ "$_pt" -gt 0 ] && _pw="paused at ${_pt} C, back at $((_pt - 2)) C"
      [ "$_pl" -gt 0 ] && _pw="${_pw:+$_pw; }held at ${_pl}%"
      [ "$_bg" = 1 ] && _pw="${_pw:+$_pw; }bypass while $(grep -c . "$HC_DATA/batp.games") game(s) run$([ "$_bgs" = 1 ] && echo " with the screen on")"
      st chg_pause applied "$_pw; switches ($_how): ${_nl% }; the one that works is found the first time charging is paused ($_bd)"
    fi
    [ "$_bh" = 1 ] && st bat_hist applied "level, temperature and screen every 5 min, last 48 h; hours at 40 / 45 C over 7 days; capacity measured from charges of 30% or more ($_bd)"
    if [ "$_lbo" = 1 ]; then
      _lw=""
      case "$_lbs" in *1*) _lw="${_lbt}% Battery Saver" ;; esac
      case "$_lbs" in *2*) _lw="${_lw:+$_lw, }15% Data Saver" ;; esac
      case "$_lbs" in *3*) _lw="${_lw:+$_lw, }10% idle apps to rare" ;; esac
      case "$_lbs" in *4*) _lw="${_lw:+$_lw, }5% background closed" ;; esac
      st low_bat applied "$_lw; each stage left 3% higher or on the charger, with everything put back ($_bd)"
    fi
    [ "$_nsv" != 0 ] && st night_saver applied "Battery Saver from $(printf '%02d:00' "$_nf") to $(printf '%02d:00' "$_nt") on battery; off on the charger or when you turn it off ($_bd)"
    [ "$_bw" = 1 ] && st temp_warn applied "notification at ${_bwt} C$([ "$_bwr" = 1 ] && echo " (earlier when it rises 3 C in 5 min from $((_bwt - 4)) C)"), again after it was 3 C cooler$([ "$_bwc" = 1 ] && echo "; names the busiest app, GPU load and charging power") ($_bd)"
  else
    [ "$_bp" = 1 ] && st chg_pause failed "keeper did not start"
    [ "$_bh" = 1 ] && st bat_hist failed "keeper did not start"
    [ "$_bw" = 1 ] && st temp_warn failed "keeper did not start"
    [ "$_lbo" = 1 ] && st low_bat failed "keeper did not start"
    [ "$_nsv" != 0 ] && st night_saver failed "keeper did not start"
  fi
}

# game_mode - Android Game Mode (Android 13+): battery mode with an FPS cap and a lower render
# resolution for the chosen games (game_mode_pkgs, empty = every installed game Android knows).
# Android keeps the game mode across reboots: game.save holds the mode before, so off puts it back.
hc_game_cur() { cmd game list-modes "$1" </dev/null 2>/dev/null | sed -n 's/.*current mode: *\([A-Za-z]*\).*/\1/p' | head -n 1; }
# hc_game_api: 14 = Android 14+ Game Mode (list-modes reads the mode), 13 = Android 13 (set / mode /
# reset only, no way to read the mode or to ask whether an app is a game), 0 = no Game Mode service
hc_game_api() {
  [ -n "${HC_GAPI:-}" ] && { echo "$HC_GAPI"; return; }
  _gh=$(cmd game help </dev/null 2>/dev/null)
  case "$_gh" in *list-modes*) HC_GAPI=14 ;; *"set --mode"*|*"mode [--user"*) HC_GAPI=13 ;; *) HC_GAPI=0 ;; esac
  echo "$HC_GAPI"
}
# hc_game_list: game_mode_pkgs, or every user app Android counts as a game (read once per boot)
hc_game_list() {
  _hl=$(cfg game_mode_pkgs "" | tr -d ' \r' | tr ',' '\n' | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$' | sort -u)
  if [ -n "$_hl" ]; then echo "$_hl"; return 0; fi
  # Android 13 cannot tell which apps are games: only a list chosen by hand works there
  [ "$(hc_game_api)" = 14 ] || return 0
  if [ -z "${HC_GAMES_DONE:-}" ]; then
    HC_GAMES=""
    for _p in $(pm list packages -3 </dev/null 2>/dev/null | sed -n 's/^package://p' | tr -d '\r'); do
      case "$(hc_game_cur "$_p")" in ''|unsupported) ;; *) HC_GAMES="$HC_GAMES$_p
" ;; esac
    done
    HC_GAMES_DONE=1
  fi
  printf '%s' "$HC_GAMES"
}
f_game_mode() {
  if ! on game_mode; then
    hc_game_reset
    st game_mode off
    return
  fi
  _gapi=$(hc_game_api)
  if [ "$_gapi" = 0 ]; then
    hc_game_reset
    st game_mode skipped "no Game Mode service on this ROM (Android 13 or newer needed)"
    return
  fi
  # FPS cap: the WebUI offers what this panel can show; never above the fastest panel mode
  _gf=$(num game_mode_fps 60)
  { [ "$_gf" -lt 24 ] && [ "$_gf" != 0 ]; } || [ "$_gf" -gt 240 ] && _gf=60
  _gmx=$(dumpsys display </dev/null 2>/dev/null | grep -m 1 -i 'supportedModes' | grep -o 'fps=[0-9]*' | cut -d= -f2 | sort -n | tail -n 1)
  case "$_gmx" in ''|*[!0-9]*) _gmx=0 ;; esac
  [ "$_gmx" -ge 24 ] && [ "$_gf" -gt "$_gmx" ] && { log "  game_mode: ${_gf} FPS is above the panel (${_gmx} Hz), ${_gmx} used"; _gf=$_gmx; }
  _gr=$(rng game_mode_scale 80 50 100); [ "$_gr" = 0 ] && _gr=100
  _auto=0; [ -z "$(cfg game_mode_pkgs "" | tr -d ' \r,')" ] && _auto=1
  # the chosen games, or every user app Android counts as a game (its game mode is not "unsupported")
  # not $(...): the list of installed games is read once per boot and kept for the battery keeper
  hc_game_list > "$HC_DATA/.games.$$"; _gl=$(cat "$HC_DATA/.games.$$" 2>/dev/null); rm -f "$HC_DATA/.games.$$"
  # games no longer in the list get their old mode back
  hc_game_reset "$(echo "$_gl" | tr '\n' ',')"
  if [ -z "$(echo "$_gl" | tr -d '\n')" ]; then
    if [ "$_auto" = 1 ] && [ "$_gapi" = 13 ]; then st game_mode skipped "Android 13 cannot list the games: choose them in the list"
    elif [ "$_auto" = 1 ]; then st game_mode skipped "no installed app is a game for Android"
    else st game_mode skipped "no game chosen"; fi
    return
  fi
  _ok=0; _ng=0; _fl=0; _names=""; _gfa=$_gf
  _sc=""; [ "$_gr" -lt 100 ] && _sc=$(awk -v r="$_gr" 'BEGIN { printf "%.2f", r / 100 }' | sed 's/0$//')
  for _p in $_gl; do
    pm path "$_p" </dev/null >/dev/null 2>&1 || continue
    if [ "$_gapi" = 14 ]; then
      _cm=$(hc_game_cur "$_p")
      case "$_cm" in ''|unsupported) _ng=$((_ng + 1)); log "  game_mode: $_p is not a game for Android"; continue ;; esac
    else
      # Android 13 cannot read the mode: standard (the default) comes back when this is turned off
      _cm=standard
    fi
    grep -q "^$_p|" "$HC_DATA/game.save" 2>/dev/null || echo "$_p|$_cm" >> "$HC_DATA/game.save"
    # start from no interventions, then battery mode with the chosen ones
    cmd game reset --user 0 --mode 3 "$_p" </dev/null >/dev/null 2>&1
    # Android 13 wants --mode first and has no --user for set (it uses the current user)
    _ga="--mode 3"
    [ -n "$_sc" ] && _ga="$_ga --downscale $_sc"
    [ "$_gf" -gt 0 ] && _ga="$_ga --fps $_gf"
    [ "$_gapi" = 14 ] && _ga="$_ga --user 0"
    # shellcheck disable=SC2086
    _go=$(cmd game set $_ga "$_p" </dev/null 2>&1)
    case "$_go" in *[Ee]rror*|*[Ee]xception*|*[Uu]nknown*|*[Ii]nvalid*)
      log "  game_mode: $_p set: $_go"
      # Android 13 only takes 30 / 45 / 60 / 90 / 120: the nearest one below
      _gn=0; for _v in 30 45 60 90 120; do [ "$_v" -le "$_gf" ] && _gn=$_v; done
      if [ "$_gf" -gt 0 ] && [ "$_gn" -gt 0 ] && [ "$_gn" != "$_gf" ]; then
        _ga=$(echo "$_ga" | sed "s/--fps $_gf/--fps $_gn/")
        # shellcheck disable=SC2086
        cmd game set $_ga "$_p" </dev/null >/dev/null 2>&1 && { log "  game_mode: $_p set again with ${_gn} FPS"; _gfa=$_gn; }
      fi ;;
    esac
    _gmo=$(cmd game mode --user 0 battery "$_p" </dev/null 2>&1); _gmr=$?
    _gok=0
    if [ "$_gapi" = 14 ]; then
      [ "$(hc_game_cur "$_p")" = battery ] && _gok=1
    else
      # Android 13: the mode command itself says whether battery mode was set
      [ "$_gmr" = 0 ] && case "$_gmo" in *"not supported"*|*[Ii]nvalid*|*[Ee]rror*|*[Ee]xception*) ;; *) _gok=1 ;; esac
      [ "$_gok" = 1 ] || {
        _ng=$((_ng + 1)); log "  game_mode: $_p: $_gmo"
        cmd game reset --user 0 "$_p" </dev/null >/dev/null 2>&1
        sed -i "/^$_p|/d" "$HC_DATA/game.save" 2>/dev/null; continue
      }
    fi
    if [ "$_gok" = 1 ]; then
      _ok=$((_ok + 1)); [ "$_ok" -le 4 ] && _names="$_names${_names:+, }$_p"
    else
      _fl=$((_fl + 1)); log "  game_mode: $_p did not switch to battery mode"
    fi
  done
  _what="battery mode$([ "$_gf" -gt 0 ] && echo ", ${_gfa} FPS")$([ "$_gr" -lt 100 ] && echo ", ${_gr}% resolution")"
  _more=""; [ "$_ok" -gt 4 ] && _more=" +$((_ok - 4)) more"
  _x="$([ "$_ng" -gt 0 ] && echo "; $_ng not a game for Android")$([ "$_fl" -gt 0 ] && echo "; $_fl refused")"
  if [ "$_ok" -gt 0 ] && [ "$_fl" -eq 0 ]; then st game_mode applied "$_ok game(s), $_what: $_names$_more$_x"
  elif [ "$_ok" -gt 0 ]; then st game_mode partial "$_ok game(s), $_what: $_names$_more$_x"
  elif [ "$_fl" -gt 0 ]; then st game_mode failed "Game Mode refused every game$_x"
  else st game_mode skipped "none of the chosen apps is installed or a game for Android$_x"
  fi
}

f_refresh_rate() {
  _hz=$(rng refresh_rate 0 30 165)
  [ "$_hz" = 0 ] && { restore_feature refresh_rate; st refresh_rate off; return; }
  on rr_adapt && { st refresh_rate skipped "Adaptive refresh rate is on and sets the rates"; return; }
  cnt_reset
  set_s refresh_rate system peak_refresh_rate "$_hz.0"
  if [ "$_hz" -lt 60 ]; then
    set_s refresh_rate system min_refresh_rate "$_hz.0"
  else
    # an earlier cap below 60 Hz lowered min_refresh_rate: give it back
    restore_feature refresh_rate min_refresh_rate
  fi
  set_s refresh_rate secure user_refresh_rate "$_hz"
  set_s refresh_rate secure miui_refresh_rate "$_hz"
  fin refresh_rate "peak ${_hz}Hz"
}

# rr_app - lower rate for chosen apps (common/rr_watch.sh): with Adaptive refresh rate its keeper caps
# the rates itself; without it a keeper in app mode leaves the ROM rates alone until a chosen app is
# in front. Runs after f_refresh_rate, so a fixed rate cap is what comes back when the app is closed.
f_rr_app() {
  on rr_app || { st rr_app off; return; }
  if [ "${HC_RRAPP:-0}" = 0 ]; then
    if [ -z "$(cfg rr_app_pkgs "")" ]; then st rr_app off "no apps picked"
    elif [ ! -r /dev/cpuset/top-app/cgroup.procs ]; then st rr_app skipped "no top-app cpuset (/dev/cpuset/top-app) to see the app on screen"
    else st rr_app skipped "none of the picked apps has a valid package name"; fi
    return
  fi
  _an=$(grep -c . "$HC_DATA/rr_app.list" 2>/dev/null)
  if on rr_adapt; then
    if _rq=$(hc_rr_pid); then
      st rr_app applied "${HC_RRAPP} Hz at most while one of $_an chosen apps is on screen, checked at each touch (Adaptive refresh rate keeper pid $_rq)"
    else
      st rr_app failed "the Adaptive refresh rate keeper is not running"
    fi
    return
  fi
  if ! command -v getevent >/dev/null 2>&1 || ! command -v mkfifo >/dev/null 2>&1; then
    st rr_app skipped "no getevent / mkfifo on this ROM"; return
  fi
  _mi=0
  case "$(settings get secure miui_refresh_rate </dev/null 2>/dev/null)" in ''|null) ;; *) _mi=1 ;; esac
  _rh=$(rng rr_hold 1 1 5); [ "$_rh" = 0 ] && _rh=1
  nohup sh "$MODDIR/common/rr_watch.sh" 0 0 "$_rh" "$_mi" "$HC_RRAPP" app >/dev/null 2>&1 &
  _i=0; while [ "$_i" -lt 5 ] && ! hc_rr_pid >/dev/null; do sleep 1; _i=$((_i + 1)); done
  if _rq=$(hc_rr_pid); then
    st rr_app applied "${HC_RRAPP} Hz at most while one of $_an chosen apps is on screen, the ROM rate otherwise; checked at each touch (keeper pid $_rq)"
  else
    st rr_app failed "keeper did not start ($(cat "$HC_DATA/rr_watch.state" 2>/dev/null || echo "no getevent"))"
  fi
}

# screen_res - lower screen resolution: wm size and wm density at screen_res % (90 / 80 / 75), so
# everything keeps its size on screen and the GPU draws fewer pixels. Android keeps both after a
# reboot, so the size and density that were set before are recorded (none = no override) and come
# back when this is turned off, on Revert and on uninstall. A size or density changed after HyperCool
# set its own (Settings > Display size) becomes the new base.
hc_wm() { # <size|density> <Physical|Override>: "Physical size: 1080x2400", "Override density: 396"
  wm "$1" </dev/null 2>/dev/null | tr -d '\r' | sed -n "s/^$2 $1: *//p" | head -n 1
}
f_screen_res() {
  _sr=$(num screen_res 0); case "$_sr" in 90|80|75) ;; *) _sr=0 ;; esac
  if [ "$_sr" = 0 ]; then
    restore_feature screen_res; rm -f "$HC_DATA/screen_res.set"
    st screen_res off; return
  fi
  _ps=$(hc_wm size Physical); _os=$(hc_wm size Override)
  _pd=$(hc_wm density Physical); _od=$(hc_wm density Override)
  case "$_ps" in [0-9]*x[0-9]*) ;; *) st screen_res skipped "screen size not readable (wm size)"; return ;; esac
  case "$_pd" in ''|*[!0-9]*) st screen_res skipped "screen density not readable (wm density)"; return ;; esac
  cnt_reset
  # what HyperCool set last time; anything else now is the user's (or the ROM's) own: the new base
  # (size and density each on their own: Settings > Display size only changes the density)
  _last=$(cat "$HC_DATA/screen_res.set" 2>/dev/null)
  if [ -n "$_last" ]; then
    [ "${_last% *}" != "${_os:-none}" ] && sed -i '/^screen_res|wm|display|size|/d' "$HC_ROMBAK" 2>/dev/null
    [ "${_last#* }" != "${_od:-none}" ] && sed -i '/^screen_res|wm|display|density|/d' "$HC_ROMBAK" 2>/dev/null
  fi
  recv screen_res wm display size "${_os:-none}"
  recv screen_res wm display density "${_od:-none}"
  _bs=$(sed -n 's/^screen_res|wm|display|size|//p' "$HC_ROMBAK" | tail -n 1)
  _bd=$(sed -n 's/^screen_res|wm|display|density|//p' "$HC_ROMBAK" | tail -n 1)
  case "$_bs" in [0-9]*x[0-9]*) ;; *) _bs=$_ps ;; esac
  case "$_bd" in ''|*[!0-9]*) _bd=$_pd ;; esac
  _w=${_bs%x*}; _h=${_bs#*x}
  # even numbers, and the density in the same proportion (sizes on screen stay the same)
  _nw=$(( (_w * _sr / 100 + 1) / 2 * 2 )); _nh=$(( (_h * _sr / 100 + 1) / 2 * 2 )); _nd=$(( (_bd * _sr + 50) / 100 ))
  wm size "${_nw}x${_nh}" </dev/null >/dev/null 2>&1
  wm density "$_nd" </dev/null >/dev/null 2>&1
  if [ "$(hc_wm size Override)" = "${_nw}x${_nh}" ] && [ "$(hc_wm density Override)" = "$_nd" ]; then
    cnt_ok; echo "${_nw}x${_nh} $_nd" > "$HC_DATA/screen_res.set"
    fin screen_res "${_sr}%: ${_nw}x${_nh}, density $_nd (was ${_bs}, $_bd)"
  else
    cnt_fail; log "  screen_res: wm did not keep ${_nw}x${_nh} / $_nd"
    restore_feature screen_res; rm -f "$HC_DATA/screen_res.set"
    fin screen_res
  fi
}

f_anim_scale() {
  _a=$(rng anim_scale 0 10 100)
  [ "$_a" = 0 ] && { restore_feature anim_scale; st anim_scale off; return; }
  if [ "$_a" -ge 100 ]; then _s=1.0; else _s=0.$(printf '%02d' "$_a" | sed 's/0$//'); fi
  cnt_reset
  set_s anim_scale global window_animation_scale "$_s"
  set_s anim_scale global transition_animation_scale "$_s"
  set_s anim_scale global animator_duration_scale "$_s"
  fin anim_scale "animation scale ${_s}x"
}

# ================================================================ MORE tab
# Extra features (safe ones default ON). Definitions live in common/xfeatures.sh.
. "${MODDIR:-/data/adb/modules/hypercool}/common/xfeatures.sh"
