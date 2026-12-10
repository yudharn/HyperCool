#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# HyperCool - CPU keeper: puts the big/little frequency caps and the prime-core parking back
# when the ROM undoes them. Only started when one of these features was applied at boot.
# Reads $HC_DATA/cpu_keep.list (written by service.sh):
#   node|<scaling_max_freq path>|<cap kHz>|<lock 0/1>   raised above the cap -> written back
#   park|<cpu>|<core_ctl dir>                            core_ctl off / max_cpus raised -> parked again
export PATH=/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin:/data/adb/magisk:"$PATH"
HC_DATA=${HC_DATA:-/data/adb/hypercool}
MODDIR=${MODDIR:-/data/adb/modules/hypercool}
[ -f "$MODDIR/common/klog.sh" ] && . "$MODDIR/common/klog.sh" || { klog() { :; }; kstop() { :; }; }
LIST=$HC_DATA/cpu_keep.list
PIDF=$HC_DATA/cpu_watch.pid
STATE=$HC_DATA/cpu_watch.state
STEP=${HC_STEP:-30}
BACKOFF=${HC_BACKOFF:-600}
MAXFIX=5

_old=$(cat "$PIDF" 2>/dev/null)
case "$_old" in ''|*[!0-9]*) ;; *)
  [ "$_old" != "$$" ] && grep -q cpu_watch "/proc/$_old/cmdline" 2>/dev/null && exit 0 ;;
esac
echo $$ > "$PIDF"

num() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; }
# write even when the node is read-only (0444), then put the mode back
wr() {
  [ -e "$1" ] || return 1
  _m=$(stat -c %a "$1" 2>/dev/null)
  chmod u+w "$1" 2>/dev/null
  _r=0; { echo "$2" > "$1"; } 2>/dev/null || _r=1
  [ -n "$_m" ] && chmod "$_m" "$1" 2>/dev/null
  return $_r
}

# A parking attempt changes min_cpus/max_cpus/enable one by one. If it is interrupted (uninstall,
# disable, reboot) in the middle, put the original values back instead of leaving the core restricted
# with a half-applied state. Cleared after a successful attempt so later signals keep it parked.
_pb_dir=""; _pb_min=""; _pb_max=""; _pb_enable=""
park_rollback() {
  [ -n "$_pb_dir" ] || return 0
  _d=$_pb_dir
  case "$_pb_min" in ''|*[!0-9]*) ;; *) [ -f "$_d/min_cpus" ] && wr "$_d/min_cpus" "$_pb_min" ;; esac
  case "$_pb_max" in ''|*[!0-9]*) ;; *) [ -f "$_d/max_cpus" ] && wr "$_d/max_cpus" "$_pb_max" ;; esac
  case "$_pb_enable" in 0|1) [ -f "$_d/enable" ] && wr "$_d/enable" "$_pb_enable" ;; esac
  _pb_dir=""
}
trap 'park_rollback; rm -f "$PIDF"; exit 0' INT TERM

TOT=0; WIN=0; WSTART=$(date +%s)
while :; do
  [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] || [ ! -d "$MODDIR" ] && { _why="module disabled or removed"; break; }
  [ -s "$LIST" ] || { _why="nothing left to keep (no CPU cap or parking in the list)"; break; }
  _fix=""
  while IFS='|' read -r _t _a _b _c; do
    case "$_t" in
      node)
        num "$_b" || continue
        _cur=$(cat "$_a" 2>/dev/null); num "$_cur" || continue
        # only a value ABOVE the cap is undone (an older screen-off profile lowered it on purpose)
        if [ "$_cur" -gt "$_b" ]; then
          if wr "$_a" "$_b"; then
            [ "$_c" = 1 ] && chmod 0444 "$_a" 2>/dev/null
            _fix="$_fix ${_a#/sys/devices/system/cpu/cpufreq/}"
          fi
        fi ;;
      park)
        _d=$_b
        [ -f "$_d/enable" ] && [ -f "$_d/max_cpus" ] || continue
        if [ "$(cat "$_d/enable" 2>/dev/null)" != 1 ] || [ "$(cat "$_d/max_cpus" 2>/dev/null)" != 0 ]; then
          # limits before re-parking: a failed or interrupted attempt must not leave them at 0
          _pb_dir=$_d
          _pb_min=$(cat "$_d/min_cpus" 2>/dev/null)
          _pb_max=$(cat "$_d/max_cpus" 2>/dev/null)
          _pb_enable=$(cat "$_d/enable" 2>/dev/null)
          _pok=1
          if [ -f "$_d/min_cpus" ]; then
            wr "$_d/min_cpus" 0 || _pok=0
            [ "$_pok" = 1 ] && [ "$(cat "$_d/min_cpus" 2>/dev/null)" = 0 ] || _pok=0
          fi
          if [ "$_pok" = 1 ]; then
            wr "$_d/max_cpus" 0 || _pok=0
            [ "$_pok" = 1 ] && [ "$(cat "$_d/max_cpus" 2>/dev/null)" = 0 ] || _pok=0
          fi
          if [ "$_pok" = 1 ]; then
            wr "$_d/enable" 1 || _pok=0
            [ "$_pok" = 1 ] && [ "$(cat "$_d/enable" 2>/dev/null)" = 1 ] || _pok=0
          fi
          if [ "$_pok" = 1 ]; then
            chmod 0444 "$_d/enable" "$_d/min_cpus" "$_d/max_cpus" 2>/dev/null
            _pb_dir=""
            _fix="$_fix park-cpu$_a"
          else
            park_rollback
          fi
        fi ;;
    esac
  done < "$LIST"
  if [ -n "$_fix" ]; then
    TOT=$((TOT + 1)); WIN=$((WIN + 1))
    echo "fixed=$TOT last=$(date '+%Y-%m-%d %H:%M:%S') what=${_fix# }" > "$STATE"
    klog cpu "cap put back" "the ROM had raised:${_fix}"
  fi
  # the ROM keeps undoing it: do not fight it every 30 s
  _now=$(date +%s)
  if [ $((_now - WSTART)) -gt 600 ]; then WIN=0; WSTART=$_now; fi
  if [ "$WIN" -ge "$MAXFIX" ]; then
    echo "fixed=$TOT last=$(date '+%Y-%m-%d %H:%M:%S') backoff=${BACKOFF}s (undone $WIN times in 10 min)" > "$STATE"
    klog cpu "pausing" "the ROM undid the cap $WIN times in 10 min, next check in $((BACKOFF / 60)) min"
    sleep "$BACKOFF"
    WIN=0; WSTART=$(date +%s)
  else
    sleep "$STEP"
  fi
done
rm -f "$PIDF"
kstop cpu "${_why:-stopped}"
exit 0
