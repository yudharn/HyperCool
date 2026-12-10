#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# HyperCool - config migration for an existing /data/adb/hypercool/config.conf
# Called by customize.sh when the module is flashed over an old install.
# A value moves to the new default only while it still holds the old default:
# anything the user chose is kept exactly as it is.

# hc_migrate_config <config-file>
# Returns 0 when a migration was applied, 1 when the config is already current.
hc_migrate_config() {
  _f=$1
  [ -f "$_f" ] || return 0
  # config version: 7 or newer is already current, so an update never migrates twice
  # and a downgrade of a newer module does not rewrite the config backwards
  _cv=$(sed -n 's/^cfg_ver=//p' "$_f" | tail -n 1 | tr -d '\r')
  case "$_cv" in
    ''|*[!0-9]*) _cv=0 ;;
    *) [ "$_cv" -ge 7 ] && return 1 ;;
  esac
  _hc_mv() { # <key> <old default> <new default>
    _cur=$(sed -n "s/^$1=//p" "$_f" | tail -n 1 | tr -d '\r')
    [ "$_cur" = "$2" ] && sed -i "s/^$1=.*/$1=$3/" "$_f"
    return 0
  }
  if [ "$_cv" -lt 4 ]; then
  # v2.3.3 battery inputs
  _hc_mv cpu_cap 95 88
  _hc_mv gpu_idle_timer 64 20
  _hc_mv walt_hispeed_load 95 99
  _hc_mv walt_up_rate 1000 5000
  _hc_mv bg_uclamp 30 25
  _hc_mv soff_radio_min 15 5
  _hc_mv soff_data_min 10 5
  _hc_mv vm_writeback 3000 6000
  _hc_mv vm_stat_interval 10 60
  _hc_mv vm_dirty_bg 10 20
  _hc_mv vm_dirty 30 40
  # the old fixed refresh pair becomes Auto: panel max while active, panel min while idle
  _ra=$(sed -n 's/^rr_active=//p' "$_f" | tail -n 1 | tr -d '\r')
  _ri=$(sed -n 's/^rr_idle=//p' "$_f" | tail -n 1 | tr -d '\r')
  if [ "$_ra" = 120 ] && [ "$_ri" = 60 ]; then
    sed -i -e 's/^rr_active=.*/rr_active=0/' -e 's/^rr_idle=.*/rr_idle=0/' "$_f"
  fi
  fi
  if [ "$_cv" -lt 5 ]; then
  # v2.5.6: its limits become a share of the little
  # cores' top speed (80% / 90%). Values set by hand keep their old meaning (bg_rel=0).
  # GPU idle timer 64 ms (only shortens the ROM timer) and the stock start level after idle.
  _bu=$(sed -n 's/^bg_uclamp=//p' "$_f" | tail -n 1 | tr -d '\r')
  _bs=$(sed -n 's/^bg_sys_uclamp=//p' "$_f" | tail -n 1 | tr -d '\r')
  case "$_bu" in ''|0|25) ;; *) _own=1 ;; esac
  case "$_bs" in ''|0|50) ;; *) _own=1 ;; esac
  if [ "${_own:-0}" = 1 ]; then
    grep -q '^bg_rel=' "$_f" || { [ -s "$_f" ] && [ -n "$(tail -c1 "$_f")" ] && echo >> "$_f"; echo 'bg_rel=0' >> "$_f"; }
  else
    _hc_mv bg_uclamp 25 80
    _hc_mv bg_sys_uclamp 50 90
  fi
  _own=0
  _hc_mv gpu_idle_timer 20 64
  _hc_mv gpu_idle_low 1 0
  # Faster network connections is tuned for speed, not battery: off by default
  _hc_mv x_net 1 0
  fi
  # v2.5.7 (cfg_ver 6): Background apps on little cores and Scheduler and governor tuning are on by default;
  # a switch that still holds the old default (off) moves to on
  if [ "$_cv" -lt 6 ]; then
  _hc_mv bg_cpuset 0 1
  _hc_mv x_sched 0 1
  fi
  # v2.5.9 (cfg_ver 7): Fewer background jobs on Strong, Aggressive Doze on Maximum and Adaptive refresh rate
  # on by default; a value that still holds the old default moves to the new one
  _hc_mv x_job_limit 0 2
  _hc_mv doze_aggr 2 3
  _hc_mv rr_adapt 0 1
  # never append to a last line without a newline: cfg_ver would join that value
  [ -s "$_f" ] && [ -n "$(tail -c1 "$_f")" ] && echo >> "$_f"
  if grep -q '^cfg_ver=' "$_f"; then
    sed -i 's/^cfg_ver=.*/cfg_ver=7/' "$_f"
  else
    echo 'cfg_ver=7' >> "$_f"
  fi
  return 0
}
