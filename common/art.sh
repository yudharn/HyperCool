#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# HyperCool - Android's own dexopt tools. Runs ONLY when started from the WebUI (Optimize apps card).
#   art.sh caps     prints "run=art|legacy|none" and "clean=1|0" (what this ROM offers, cached per build)
#   art.sh run      Android's background dexopt job now: "pm art dexopt-packages -r bg-dexopt" (ART Service, Android 14+)
#                   or "cmd package bg-dexopt-job" (older). Run it detached; the WebUI polls.
#   art.sh clean    "pm art cleanup": removes ART files of apps that are gone and other unused ones
#   art.sh stop     stop a running job (kills the command and asks Android to cancel its job)
#   art.sh poll     state for the WebUI
export PATH=/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin:/data/adb/magisk:"$PATH"

HC_DATA=${HC_DATA:-/data/adb/hypercool}
MODDIR=${MODDIR:-/data/adb/modules/hypercool}
D=$HC_DATA/art
C=$HC_DATA/art.caps
B=${HC_BAT:-/sys/class/power_supply/battery}
POWER=${HC_POWER:-/sys/power}
DATA_MNT=${HC_DATA_MNT:-/data}
WL=hypercool_art
# tenths of a degree. The job cannot be paused, so: start only under 47.0 C (where dexopt.sh resumes),
# stop at 48.0 C after two readings in a row
T_START=470
T_STOP=480
BAT_MIN=15
FREE_MIN_KB=1048576
MAX_SEC=${HC_ART_MAX_SEC:-10800}
POLL=${HC_ART_POLL:-5}

num() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; }

# ------------------------------------------------------------------- activity log
fmt_dur() { # seconds -> "12 s" / "2 min" / "3 hours"
  _fd=$1
  case "$_fd" in ''|*[!0-9]*) _fd=0 ;; esac
  if [ "$_fd" -lt 60 ]; then echo "${_fd} s"
  elif [ "$_fd" -lt 3600 ]; then echo "$(( (_fd + 30) / 60 )) min"
  else echo "$(( _fd / 3600 )) hours"; fi
}
why_txt() { # state reason -> human text
  case "$1" in
    battery) echo "battery low or not charging" ;;
    storage) echo "less than 1 GB free storage" ;;
    notemp) echo "the battery temperature could not be read" ;;
    hotstart:*) echo "battery is ${1#hotstart:} C, it must be below $((T_START / 10)) C to start" ;;
    hot:*) echo "battery reached ${1#hot:} C (limit $((T_STOP / 10)) C)" ;;
    timeout) echo "3-hour limit reached" ;;
    user) echo "stopped by you" ;;
    killed) echo "interrupted" ;;
    '') echo "stopped" ;;
    *) echo "$1" ;;
  esac
}
# exactly one Recent activity line per run; a missing klog.sh never breaks the run
alog() { # $1 action, $2 result
  [ -f "$MODDIR/common/klog.sh" ] || return 0
  HC_DATA=${HC_DATA:-/data/adb/hypercool} . "$MODDIR/common/klog.sh"
  klog tools "$1" "$2"
}

alive() {
  _p=$(cat "$D/pid" 2>/dev/null)
  num "$_p" && grep -q art.sh "/proc/$_p/cmdline" 2>/dev/null
}

# kill a command and every process it started ("pm" is a shell script that starts "cmd")
killtree() {
  _all=$(cat /proc/[0-9]*/stat 2>/dev/null | awk -v root="$1" '
    {
      line = $0
      sub(/^[0-9]+ \(.*\) [A-Za-z] /, "", line)
      split(line, f, " ")
      parent[$1] = f[1]
    }
    function descend(p,   c) {
      for (c in parent) if (parent[c] == p) descend(c)
      if (p != root) print p
    }
    END { descend(root) }')
  for _k in $_all; do kill "$_k" 2>/dev/null; done
  kill "$1" 2>/dev/null
}

dx_alive() {
  _p=$(cat "$HC_DATA/dexopt/pid" 2>/dev/null)
  num "$_p" && grep -q dexopt "/proc/$_p/cmdline" 2>/dev/null
}

caps() {
  _fp=$(getprop ro.build.fingerprint 2>/dev/null)
  if [ -n "$_fp" ] && [ -f "$C" ] && [ "$(sed -n 1p "$C" 2>/dev/null)" = "$_fp" ]; then
    sed -n '2,3p' "$C"; return 0
  fi
  _h=$(pm help 2>&1 </dev/null | tr -d '\r')
  _r=none; _c=0
  # ART Service (Android 14+): an "art" section that lists dexopt-packages and cleanup
  _a=$(printf '%s\n' "$_h" | awk '
    NF { ind = match($0, /[^[:space:]]/) - 1; if (sec && ind <= hd) sec = "" }
    !sec && $1 == "art" { sec = 1; hd = ind; next }
    sec && $1 == "dexopt-packages" { d = 1 }
    sec && $1 == "cleanup" { c = 1 }
    END { print d + 0, c + 0 }')
  case "$_a" in 1\ *) _r=art ;; esac
  case "$_a" in *\ 1) _c=1 ;; esac
  if [ "$_r" = none ] && printf '%s\n' "$_h" | grep -q 'bg-dexopt-job'; then _r=legacy; fi
  # only remember a real answer (an empty "pm help" must not stick)
  if [ -n "$_h" ] && [ -n "$_fp" ]; then
    mkdir -p "$HC_DATA"
    printf '%s\nrun=%s\nclean=%s\n' "$_fp" "$_r" "$_c" > "$C.tmp" && mv -f "$C.tmp" "$C"
  fi
  echo "run=$_r"; echo "clean=$_c"
}

case "$1" in
  caps) caps; exit 0 ;;
  stop)
    [ -d "$D" ] && alive && {
      [ -e "$D/reason" ] || echo user > "$D/reason"
      : > "$D/stop"
    }
    exit 0 ;;
  poll)
    if [ ! -f "$D/state" ]; then echo "phase=none"; exit 0; fi
    cat "$D/state"
    if alive; then echo "alive=1"; [ -e "$D/stop" ] && echo "stopreq=1"; else echo "alive=0"; fi
    echo "now=$(date +%s)"
    exit 0 ;;
  clean)
    if alive || dx_alive; then echo "busy"; exit 0; fi
    _k=$(caps | sed -n 's/^clean=//p')
    [ "$_k" = 1 ] || { echo "none"; exit 0; }
    if command -v timeout >/dev/null 2>&1; then
      _o=$(timeout 300 pm art cleanup </dev/null 2>&1); _rc=$?
    else
      _o=$(pm art cleanup </dev/null 2>&1); _rc=$?
    fi
    if [ "$_rc" -eq 0 ]; then
      _f=$(printf '%s\n' "$_o" | sed -n 's/.*Freed \([0-9][0-9]*\) bytes.*/\1/p' | head -n 1)
      if num "$_f"; then
        alog "Clean old files" "Freed $(awk -v b="$_f" 'BEGIN { if (b >= 1048576) printf "%.1f MB", b / 1048576; else printf "%d KB", b / 1024 }')"
      else alog "Clean old files" "Done"; fi
    else
      alog "Clean old files failed" "code $_rc: $(printf '%s\n' "$_o" | grep -v '^[[:space:]]*$' | head -n 1 | tr -d '\r|' | cut -c1-120)"
    fi
    printf '%s\n' "$_o" | head -n 3
    echo "rc=$_rc"
    exit 0 ;;
  run) ;;
  *) echo "usage: art.sh caps | run | clean | stop | poll"; exit 2 ;;
esac

# ------------------------------------------------------------------------- run
mkdir -p "$HC_DATA"
alive && exit 0
MODE=$(caps | sed -n 's/^run=//p')
case "$MODE" in art|legacy) ;; *) MODE=none ;; esac

START=$(date +%s)
PHASE=running

wstate() {
  {
    echo "phase=$PHASE"
    echo "mode=$MODE"
    echo "start=$START"
    echo "end=$1"
    echo "reason=$2"
  } > "$D/state.tmp" && mv -f "$D/state.tmp" "$D/state"
}

rm -rf "$D"
mkdir -p "$D" || exit 1
if [ "$MODE" = none ]; then PHASE=stopped; wstate "$(date +%s)" unsupported; exit 0; fi
if dx_alive; then PHASE=stopped; wstate "$(date +%s)" busy; exit 0; fi

# 0 = fine, 1 = not safe: a value that cannot be read is not "safe"
check() { # $1 = temperature limit, $2 = reason name for "too warm"
  _c=$(cat $B/capacity 2>/dev/null); _s=$(cat $B/status 2>/dev/null)
  num "$_c" || { REASON=battery; return 1; }
  if [ "$_c" -le "$BAT_MIN" ]; then
    case "$_s" in Charging|Full) ;; *) REASON=battery; return 1 ;; esac
  fi
  _a=$(df -k "$DATA_MNT" 2>/dev/null | tail -n 1 | awk '{print $(NF-2)}')
  num "$_a" && [ "$_a" -ge "$FREE_MIN_KB" ] || { REASON=storage; return 1; }
  _t=$(cat $B/temp 2>/dev/null)
  num "${_t#-}" || { REASON=notemp; return 1; }
  if [ "$_t" -ge "$1" ]; then REASON="$2:$((_t / 10)).$((_t % 10))"; return 1; fi
  return 0
}

REASON=""
if ! check "$T_START" hotstart; then
  PHASE=stopped; wstate "$(date +%s)" "$REASON"
  alog "Android optimizer stopped" "$(why_txt "$REASON") (elapsed 0 s)"
  exit 0
fi

echo $$ > "$D/pid"
wstate "" ""
if [ -w "$POWER/wake_lock" ]; then echo "$WL 21600000000000" > "$POWER/wake_lock" 2>/dev/null; fi

# shellcheck disable=SC2329
cleanup() {
  [ -n "$CP" ] && killtree "$CP"
  [ -w "$POWER/wake_unlock" ] && echo "$WL" > "$POWER/wake_unlock" 2>/dev/null
  if [ "$PHASE" = running ]; then
    PHASE=stopped; wstate "$(date +%s)" killed
    alog "Android optimizer stopped" "interrupted (elapsed $(fmt_dur $(( $(date +%s) - START ))))"
  fi
  rm -f "$D/pid"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

# cmd passes stdout/stderr over binder to system_server, which cannot receive
# fds of files under /data/adb (adb_data_file): "Failed transaction (2147483646)".
# Feed cmd a pipe and let cat write the output to HyperCool's own directory.
(
  {
    if [ "$MODE" = art ]; then
      pm art dexopt-packages -r bg-dexopt </dev/null 2>&1
      echo $? > "$D/rc"
    else
      cmd package bg-dexopt-job </dev/null 2>&1
      echo $? > "$D/rc"
    fi
  } | cat > "$D/out"
) &
CP=$!

STOPPED=0; HOT=0
while kill -0 "$CP" 2>/dev/null; do
  sleep "$POLL"
  if [ -e "$D/stop" ]; then STOPPED=1; break; fi
  if check "$T_STOP" hot; then HOT=0
  else
    # too warm or unreadable temperature: confirm with a second reading; anything else stops at once
    case "$REASON" in hot:*|notemp) HOT=$((HOT + 1)) ;; *) HOT=2 ;; esac
    if [ "$HOT" -ge 2 ]; then : > "$D/stop"; echo "$REASON" > "$D/reason"; STOPPED=1; break; fi
  fi
  if [ $(( $(date +%s) - START )) -ge "$MAX_SEC" ]; then : > "$D/stop"; echo timeout > "$D/reason"; STOPPED=1; break; fi
done

if [ "$STOPPED" = 1 ]; then
  killtree "$CP"
  cmd package cancel-bg-dexopt-job </dev/null >/dev/null 2>&1
  sleep 1
  END=$(date +%s)
  _rsn=$(cat "$D/reason" 2>/dev/null)
  PHASE=stopped; wstate "$END" "$_rsn"
  alog "Android optimizer stopped" "$(why_txt "$_rsn") (elapsed $(fmt_dur $((END - START))))"
  CP=""
  exit 0
fi

wait "$CP" 2>/dev/null
CP=""
RC=$(cat "$D/rc" 2>/dev/null)
num "$RC" || RC=1
END=$(date +%s)
if [ "$RC" -eq 0 ]; then
  PHASE=done; wstate "$END" ""
  alog "Android optimizer" "Finished in $(fmt_dur $((END - START)))"
else
  PHASE=failed; wstate "$END" "$(head -n 1 "$D/out" 2>/dev/null | tr -d '\r|' | cut -c1-120)"
  _rsn=$(sed -n 's/^reason=//p' "$D/state" 2>/dev/null | tail -n 1)
  [ -n "$_rsn" ] || _rsn=failed
  alog "Android optimizer failed" "$_rsn"
fi
exit 0
