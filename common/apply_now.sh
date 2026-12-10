#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# HyperCool - apply saved settings that work without a reboot (called by the WebUI)
#
# The WebUI passes the config keys that changed. Only the groups those keys belong to
# are re-run, in the same order as service.sh, so a feature that depends on another one
# (protected apps -> app bucket, refresh rate -> Heat guard, game list -> charging pause)
# sees the new values too. Boot-only work (props, overlays, ZRAM, kernel tunables without
# a way back) is deliberately not here: those keys stay "restart to apply".
MODDIR=${0%/*}
MODDIR=${MODDIR%/common}
[ -f "$MODDIR/common/functions.sh" ] || MODDIR=/data/adb/modules/hypercool
# shellcheck source=/dev/null
. "$MODDIR/common/functions.sh"

# shellcheck disable=SC2034
HC_CFG=$HC_DATA/config.conf
HC_STATUS_OUT=$HC_DATA/status_live.conf
HC_KEEP_LIST=$HC_DATA/cpu_keep.list
: > "$HC_STATUS_OUT"
log "apply now: $*"

# ---------------------------------------------------------------- helpers

# stop a keeper by its pid file (a keeper that already stopped is fine too)
hc_live_stop() {
  _lp=$(cat "$1" 2>/dev/null)
  case "$_lp" in
    ''|*[!0-9]*) rm -f "$1"; return 0 ;;
  esac
  grep -q "$2" "/proc/$_lp/cmdline" 2>/dev/null && kill "$_lp" 2>/dev/null
  _li=0
  while [ "$_li" -lt 5 ] && [ -d "/proc/$_lp" ]; do sleep 1; _li=$((_li + 1)); done
  rm -f "$1"
}

# CPU caps: put every policy back to its rated maximum and drop the 0444 lock before the
# functions below apply the saved values again. A cap that stays off therefore really goes.
# Prime-core parking entries in the keeper list are kept: only the cap nodes are rebuilt.
hc_live_cpu_restore() {
  _park=$HC_KEEP_LIST.park
  : > "$_park"
  grep '^park|' "$HC_KEEP_LIST" 2>/dev/null >> "$_park" || true
  _ppm=/proc/ppm/policy/hard_userlimit_max_cpu_freq
  _ci=-1
  for _p in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$_p" ] || continue
    _ci=$((_ci + 1))
    _mx=$(rd "$_p/cpuinfo_max_freq")
    case "$_mx" in ''|*[!0-9]*) continue ;; esac
    if [ -e "$_p/scaling_max_freq" ]; then
      chmod u+w "$_p/scaling_max_freq" 2>/dev/null
      echo "$_mx" > "$_p/scaling_max_freq" 2>/dev/null
      chmod 0644 "$_p/scaling_max_freq" 2>/dev/null
    fi
    if [ -e "$_ppm" ] && on_mtk_ok; then
      chmod u+w "$_ppm" 2>/dev/null
      echo "$_ci $_mx" > "$_ppm" 2>/dev/null
      chmod 0644 "$_ppm" 2>/dev/null
    fi
  done
  rm -f "$HC_KEEP_LIST"
}

# GPU cap: the highest table step again (Adreno max_pwrlevel 0 / devfreq max_freq).
hc_live_gpu_restore() {
  if [ -d /sys/class/kgsl/kgsl-3d0 ] && on_qcom_ok; then
    _gk=/sys/class/kgsl/kgsl-3d0
    _gtop=$( { rd "$_gk/gpu_available_frequencies"; rd "$_gk/devfreq/available_frequencies"; } |
      tr ' ' '\n' | grep -E '^[1-9][0-9]*$' | sort -n | tail -n 1)
    for _gn in max_pwrlevel devfreq/max_freq max_gpuclk; do
      [ -e "$_gk/$_gn" ] || continue
      chmod u+w "$_gk/$_gn" 2>/dev/null
      if [ "$_gn" = max_pwrlevel ]; then
        echo 0 > "$_gk/$_gn" 2>/dev/null
      elif [ -n "$_gtop" ]; then
        echo "$_gtop" > "$_gk/$_gn" 2>/dev/null
      fi
      chmod 0644 "$_gk/$_gn" 2>/dev/null
    done
  else
    for _gd in /sys/class/devfreq/*; do
      case "${_gd##*/}" in *mali*|*gpu*|*GPU*) ;; *) continue ;; esac
      if [ ! -f "$_gd/available_frequencies" ] || [ ! -e "$_gd/max_freq" ]; then continue; fi
      _gtop=$(tr ' ' '\n' < "$_gd/available_frequencies" | grep -E '^[1-9][0-9]*$' | sort -n | tail -n 1)
      [ -n "$_gtop" ] || continue
      chmod u+w "$_gd/max_freq" 2>/dev/null
      echo "$_gtop" > "$_gd/max_freq" 2>/dev/null
      chmod 0644 "$_gd/max_freq" 2>/dev/null
    done
  fi
}

# Cooler charging: let the limit this module set go before it computes a new one.
# The battery keeper does this on its own when it stays alive, but turning charge_cool
# off may leave no keeper to do it.
hc_live_charge_release() {
  if [ -s "$HC_DATA/charge_cool.ma" ]; then
    IFS='|' read -r _cn _co _ct < "$HC_DATA/charge_cool.ma"
    [ -n "$_cn" ] && [ -n "$_co" ] && [ -e "$_cn" ] && echo "$_co" > "$_cn" 2>/dev/null
    rm -f "$HC_DATA/charge_cool.ma"
  fi
  if [ -s "$HC_DATA/charge_cool.level" ]; then
    _ln=$(cat "$HC_DATA/charge_cool.node" 2>/dev/null)
    [ -n "$_ln" ] && [ -e "$_ln" ] && echo 0 > "$_ln" 2>/dev/null
    rm -f "$HC_DATA/charge_cool.level" "$HC_DATA/charge_cool.node"
  fi
}

# 5G flags the screen-off keeper and Heat guard keeper read at start. They come from
# f_nr_off at boot; a live apply sets them without resetting the modem state (the running
# keepers keep their wants, and a 5G that is off now stays off for the same reason).
hc_live_nr_vars() {
  HC_NRS=0; HC_NRH=0; HC_NRMIN=5; NR_SLOTS=""; NR_5G=""
  on nr_off || return 0
  # shellcheck disable=SC2034
  [ "$(cfg nr_off_soff 1)" = 1 ] && HC_NRS=1
  # shellcheck disable=SC2034
  [ "$(cfg nr_off_heat 0)" = 1 ] && HC_NRH=1
  HC_NRMIN=$(rng nr_off_min 5 1 60); [ "$HC_NRMIN" = 0 ] && HC_NRMIN=5
  _nl=0
  if [ -f "$MODDIR/common/nr.sh" ]; then
    # shellcheck source=/dev/null
    . "$MODDIR/common/nr.sh" && _nl=1
  fi
  if [ "$_nl" = 1 ]; then
    for _sl in 0 1; do
      _nv=$(nr_get "$_sl") || continue
      NR_SLOTS="$NR_SLOTS $_sl"
      [ $((_nv & NRBIT)) -ne 0 ] && NR_5G="$NR_5G $_sl"
    done
    NR_SLOTS=${NR_SLOTS# }; NR_5G=${NR_5G# }
  fi
}

# ---------------------------------------------------------------- which groups

_run_cpu=0; _run_gpu=0; _run_rr=0; _run_heat=0
_run_screen=0; _run_saver=0; _run_cache=0
_run_soff=0; _run_bat=0; _run_game=0; _run_charge=0
_run_bg_block=0; _run_bg_data=0; _run_protect=0; _run_bucket=0
_run_disable=0; _run_hib=0; _run_app_freezer=0
_run_doze=0; _run_devcfg=0; _run_scan=0; _run_loc=0; _run_net=0
_run_standby=0; _run_alarmq=0; _run_drainmon=0; _run_fastpair=0
_run_dozewl=0; _run_stats=0; _run_tracking=0; _run_debloat=0; _run_joyose=0
_run_nr=0; _run_gms=0; _run_ble=0

for _k in "$@"; do
  case "$_k" in
    cpu_cap|cpu_cap_lock|cpu_cap_little|cpu_cap_little_lock) _run_cpu=1 ;;
    gpu_cap|gpu_cap_lock) _run_gpu=1 ;;
    refresh_rate|rr_adapt|rr_active|rr_idle|rr_hold|rr_app|rr_app_hz|rr_app_pkgs) _run_rr=1 ;;
    heat_guard|heat_guard_temp|heat_guard_cpu|heat_guard_rr|heat_guard_bg|heat_guard_dex|heat_guard_saver) _run_heat=1 ;;
    charge_cool|charge_cool_level|charge_cool_temp) _run_charge=1; _run_bat=1 ;;
    chg_pause|chg_pause_temp|chg_pause_level|chg_pause_how|chg_pause_game|chg_pause_game_screen|chg_pause_game_pkgs) _run_bat=1 ;;
    temp_warn|temp_warn_temp|temp_warn_cause|temp_warn_rise|bat_hist) _run_bat=1 ;;
    low_bat|low_bat_level|low_bat_s1|low_bat_s2|low_bat_s3|low_bat_s4|night_saver|night_saver_from|night_saver_to) _run_bat=1 ;;
    game_mode|game_mode_fps|game_mode_scale|game_mode_pkgs) _run_game=1; _run_bat=1 ;;
    screen_res|anim_scale) _run_screen=1 ;;
    saver_policy|saver_vib|saver_constants|saver_trigger|saver_dim|smart_px) _run_saver=1 ;;
    x_cache_auto|x_cache_days|x_cache_min|x_cache_keep|x_cache_keep_pkgs|x_cache_notify) _run_cache=1 ;;
    wifi_keep|soff_radio|soff_radio_min|soff_radio_bt|soff_data|soff_data_min|soff_data_mobile|soff_data_nfc|soff_sensors|soff_sensors_min|drain_alert|drain_alert_notify|drain_alert_rate|drain_cause|drain_cause_min|wl_hunt|wl_hunt_min|alarm_hunt|alarm_hunt_rate|hibernate|hibernate_min|hibernate_mode|f2fs_gc|f2fs_gc_gb|f2fs_gc_trim|f2fs_gc_temp|f2fs_gc_notify|x_compact|x_dexopt_auto|x_dexopt_mode|x_dexopt_notify) _run_soff=1 ;;
    nr_off|nr_off_soff|nr_off_min|nr_off_heat) _run_soff=1; _run_heat=1; _run_nr=1 ;;
    protect_apps|protect_pkgs) _run_protect=1; _run_bg_block=1; _run_bucket=1; _run_dozewl=1 ;;
    bg_block|bg_block_pkgs|bg_block_exact) _run_bg_block=1; _run_bucket=1 ;;
    bg_data|bg_data_pkgs) _run_bg_data=1 ;;
    app_bucket) _run_bucket=1 ;;
    app_disable|app_disable_pkgs) _run_disable=1 ;;
    app_hib) _run_hib=1 ;;
    app_freezer) _run_app_freezer=1 ;;
    doze_aggr|doze_custom) _run_doze=1 ;;
    devcfg_lock) _run_devcfg=1 ;;
    scan_off) _run_scan=1 ;;
    loc_throttle) _run_loc=1 ;;
    net_save) _run_net=1 ;;
    standby) _run_standby=1 ;;
    alarm_quota) _run_alarmq=1 ;;
    drain_monitor) _run_drainmon=1 ;;
    fastpair_off) _run_fastpair=1 ;;
    gms_doze) _run_gms=1 ;;
    ble_soff) _run_ble=1 ;;
    dozewl_clean) _run_dozewl=1 ;;
    stats_reduce) _run_stats=1 ;;
    tracking_off) _run_tracking=1 ;;
    debloat) _run_debloat=1 ;;
    joyose_off) _run_joyose=1 ;;
  esac
done

# ---------------------------------------------------------------- kernel

if [ "$_run_cpu" = 1 ]; then
  log "apply now: CPU caps"
  hc_live_stop "$HC_DATA/cpu_watch.pid" cpu_watch
  hc_live_cpu_restore
  f_cpu_cap
  f_cpu_cap_little
  if [ -f "$HC_KEEP_LIST.park" ]; then
    [ -s "$HC_KEEP_LIST.park" ] && cat "$HC_KEEP_LIST.park" >> "$HC_KEEP_LIST"
    rm -f "$HC_KEEP_LIST.park"
  fi
  f_cpu_keeper
fi

if [ "$_run_gpu" = 1 ]; then
  log "apply now: GPU cap"
  hc_live_gpu_restore
  f_gpu_cap
fi

# ---------------------------------------------------------------- refresh rate

if [ "$_run_rr" = 1 ]; then
  log "apply now: refresh rate"
  # shellcheck disable=SC2034
  HC_RRAPP=$(hc_rr_app_prep)
  f_rr_adapt
  f_refresh_rate
  # shellcheck disable=SC2034
  HC_RRAPP=$(hc_rr_app_prep)
  f_rr_app
fi

# ---------------------------------------------------------------- screen

if [ "$_run_screen" = 1 ]; then
  log "apply now: screen"
  f_screen_res
  f_anim_scale
fi

# ---------------------------------------------------------------- Battery Saver

if [ "$_run_saver" = 1 ]; then
  log "apply now: Battery Saver"
  f_saver_policy
  f_saver_trigger
  f_saver_dim
  f_smart_px
fi

# ---------------------------------------------------------------- apps and ROM settings
# Same order as service.sh: a blocked app's protect record goes back first, then protected
# apps, then the bucket pass that skips both, and so on.

if [ "$_run_bg_block" = 1 ]; then f_bg_block; fi
if [ "$_run_bg_data" = 1 ]; then f_bg_data; fi
if [ "$_run_protect" = 1 ]; then
  f_protect_apps
  # the running keepers read protected.list, so the new list reaches them without a restart
  hc_write_protected
fi
if [ "$_run_bucket" = 1 ]; then f_app_bucket; fi
if [ "$_run_disable" = 1 ]; then f_app_disable; fi
if [ "$_run_app_freezer" = 1 ]; then f_app_freezer; fi
if [ "$_run_doze" = 1 ]; then f_doze_aggr; fi
if [ "$_run_devcfg" = 1 ]; then f_devcfg_lock; fi
if [ "$_run_gms" = 1 ]; then f_gms_doze_verify; fi
if [ "$_run_scan" = 1 ]; then f_scan_off; fi
if [ "$_run_loc" = 1 ]; then f_loc_throttle; fi
if [ "$_run_net" = 1 ]; then f_net_save; fi
if [ "$_run_standby" = 1 ]; then f_standby; fi
if [ "$_run_alarmq" = 1 ]; then f_alarm_quota; fi
if [ "$_run_drainmon" = 1 ]; then f_drain_monitor; fi
if [ "$_run_fastpair" = 1 ]; then f_fastpair_off; fi
if [ "$_run_ble" = 1 ]; then f_ble_soff; fi
if [ "$_run_dozewl" = 1 ]; then f_dozewl_clean; fi
if [ "$_run_hib" = 1 ]; then f_app_hib; fi
if [ "$_run_stats" = 1 ]; then f_stats_reduce; fi
if [ "$_run_tracking" = 1 ]; then f_tracking_off; fi
if [ "$_run_debloat" = 1 ]; then f_debloat; fi
if [ "$_run_joyose" = 1 ]; then f_joyose_off; fi

# ---------------------------------------------------------------- cache keeper

if [ "$_run_cache" = 1 ]; then
  log "apply now: cache keeper"
  f_x_cache_auto
  f_x_cache_keep
  f_x_cache_notify
fi

# ---------------------------------------------------------------- screen-off keeper, then Heat guard
# Boot order matters: both keepers read the 5G flags, and Heat guard changes the refresh
# rate set by Adaptive refresh rate. A live change restarts them the same way.

if [ "$_run_soff" = 1 ]; then
  log "apply now: screen-off keeper"
  hc_live_nr_vars
  f_soff_prof
fi

if [ "$_run_heat" = 1 ]; then
  log "apply now: Heat guard"
  hc_live_nr_vars
  f_heat_guard
fi

# 5G status last, like at boot: it reads the keepers that are running now
if [ "$_run_nr" = 1 ]; then
  if on nr_off; then
    if [ "${HC_NRS:-0}" = 0 ] && [ "${HC_NRH:-0}" = 0 ]; then
      st nr_off skipped "neither 'during screen-off' nor 'while Heat guard is cooling' is ticked"
    else
      f_nr_off_status
    fi
  else
    st nr_off off
  fi
fi

# ---------------------------------------------------------------- game list, charging, battery keeper

if [ "$_run_game" = 1 ]; then
  log "apply now: Game battery mode"
  f_game_mode
fi

if [ "$_run_charge" = 1 ]; then
  log "apply now: Cooler charging"
  # stop the battery keeper first: it holds the old level in memory and would write it back
  hc_bat_stop
  hc_live_charge_release
  f_charge_cool
fi

if [ "$_run_bat" = 1 ]; then
  log "apply now: battery keeper"
  f_bat_watch
fi

echo "@@LIVE"
cat "$HC_STATUS_OUT" 2>/dev/null
echo "@@END"
exit 0
