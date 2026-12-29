#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# Simulation tests for Android optimizer (common/art.sh) Recent activity logging

set -u

ROOT=/tmp/opencode/art_activity_test
SRC=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$ROOT/bin:$PATH"
D=$ROOT/data
SH_ART=$ROOT/new/art.sh
PASS=0
FAIL=0

mkdir -p "$ROOT/new/common" "$ROOT/bin"
cp "$SRC/common/art.sh" "$ROOT/new/" || exit 1
cp "$SRC/common/klog.sh" "$ROOT/new/common/" || exit 1

# fake pm: caps help, the bg-dexopt job (fast / slow / fail), cancel
command cat > "$ROOT/bin/pm" <<'EOS'
#!/bin/sh
case "$1 $2" in
  "help "*|"help")
    if [ -f "$FAKE_NO_ART" ]; then echo "usage: pm list packages"; else
      printf 'usage: pm <command>\n\nart\n  dexopt-packages\n  cleanup\n'
    fi ;;
  "art dexopt-packages")
    if [ -f "$FAKE_FAIL" ]; then echo "Failure: dexopt failed"; exit 1; fi
    if [ -f "$FAKE_SLOW" ]; then sleep 30; fi
    echo "Success"; exit 0 ;;
  "art cleanup") echo "cleaned" ;;
  "package cancel-bg-dexopt-job") : ;;
  *) : ;;
esac
EOS
chmod +x "$ROOT/bin/pm"

# fake cmd (legacy path / cancel)
command cat > "$ROOT/bin/cmd" <<'EOS'
#!/bin/sh
case "$1 $2" in
  "package bg-dexopt-job")
    if [ -f "$FAKE_FAIL" ]; then echo "Failure: bg job failed"; exit 1; fi
    if [ -f "$FAKE_SLOW" ]; then sleep 30; fi
    echo "Success"; exit 0 ;;
  "package cancel-bg-dexopt-job") : ;;
  *) : ;;
esac
EOS
chmod +x "$ROOT/bin/cmd"

# fake df: small /data when the fixture exists
command cat > "$ROOT/bin/df" <<'EOS'
#!/bin/sh
if [ -f "$FAKE_LOW_STORAGE" ]; then
  echo "/dev/block/x 100000 99000 1000 99% /data"
else
  echo "/dev/block/x 235089884 180355088 54603724 77% /data"
fi
EOS
chmod +x "$ROOT/bin/df"

reset_env() {
  for p in $(ps -eo pid,args 2>/dev/null | awk -v r="$ROOT" '$0 ~ r && $0 !~ /art_activity_test|awk/ {print $1}'); do kill -9 "$p" 2>/dev/null; done
  sleep 0.2
  rm -rf "$D"
  mkdir -p "$D/battery" "$D/klogdir"
  printf '80\n' > "$D/battery/capacity"
  printf 'Discharging\n' > "$D/battery/status"
  printf '300\n' > "$D/battery/temp"
  export HC_DATA="$D" MODDIR="$ROOT/new" HC_KLOG="$D/keeper.log"
  export HC_BAT="$D/battery" HC_POWER="$D/power" HC_DATA_MNT="$D/mnt"
  export HC_ART_POLL=0.1
  unset HC_ART_MAX_SEC FAKE_SLOW FAKE_FAIL FAKE_NO_ART FAKE_LOW_STORAGE
  rm -f "$D/slow" "$D/fail" "$D/noart" "$D/lowstorage"
}

# wait for a phase in art.sh's state (space separated list allowed)
wait_phase() { # $1 = wanted phases, $2 = timeout in 0.1 s ticks
  i=0
  while [ "$i" -lt "$2" ]; do
    _ph=$(sed -n 's/^phase=//p' "$D/art/state" 2>/dev/null | tail -n 1)
    case " $1 " in *" $_ph "*) return 0 ;; esac
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

check() { # name condition...
  if eval "$2"; then echo "PASS: $1"; PASS=$((PASS + 1)); else echo "FAIL: $1 :: $2"; FAIL=$((FAIL + 1)); fi
}

count_lines() { grep -c . "$D/keeper.log" 2>/dev/null || echo 0; }

test_completed() {
  echo "=== art: completed run logs exactly one 'Android optimizer' line ==="
  reset_env
  sh "$SH_ART" run >/dev/null 2>&1
  check "phase done" 'grep -q "^phase=done$" "$D/art/state"'
  check "one activity line" "[ $(count_lines) -eq 1 ]"
  check "action Android optimizer" 'grep -q "^[^|]*|tools|Android optimizer|Finished in " "$D/keeper.log"'
}

test_failed() {
  echo "=== art: failed run logs exactly one 'failed' line with the reason ==="
  reset_env
  : > "$D/fail"
  FAKE_FAIL="$D/fail" sh "$SH_ART" run >/dev/null 2>&1
  check "phase failed" 'grep -q "^phase=failed$" "$D/art/state"'
  check "one activity line" "[ $(count_lines) -eq 1 ]"
  check "action Android optimizer failed" 'grep -q "^[^|]*|tools|Android optimizer failed|" "$D/keeper.log"'
  check "reason captured" 'grep "Android optimizer failed" "$D/keeper.log" | grep -q "Failure: dexopt failed"'
}

test_stopped_user() {
  echo "=== art: user stop logs one 'stopped' line with reason and elapsed ==="
  reset_env
  : > "$D/slow"
  FAKE_SLOW="$D/slow" sh "$SH_ART" run >/dev/null 2>&1 &
  _bg=$!
  sleep 1
  sh "$SH_ART" stop
  wait "$_bg" 2>/dev/null
  check "phase stopped" 'grep -q "^phase=stopped$" "$D/art/state"'
  check "one activity line" "[ $(count_lines) -eq 1 ]"
  check "action stopped" 'grep -q "^[^|]*|tools|Android optimizer stopped|stopped by you (elapsed " "$D/keeper.log"'
}

test_stopped_guard() {
  echo "=== art: initial guard rejections log one 'stopped' line ==="
  # low battery
  reset_env
  printf '5\n' > "$D/battery/capacity"
  sh "$SH_ART" run >/dev/null 2>&1
  check "phase stopped (battery)" 'grep -q "^reason=battery$" "$D/art/state"'
  check "one line (battery)" "[ $(count_lines) -eq 1 ]"
  check "battery reason text" 'grep -q "Android optimizer stopped|battery low or not charging" "$D/keeper.log"'
  # hot battery
  reset_env
  printf '500\n' > "$D/battery/temp"
  sh "$SH_ART" run >/dev/null 2>&1
  check "hot reason text" 'grep -q "Android optimizer stopped|battery is 50.0 C, it must be below 47 C" "$D/keeper.log"'
  # low storage
  reset_env
  : > "$D/lowstorage"
  FAKE_LOW_STORAGE="$D/lowstorage" sh "$SH_ART" run >/dev/null 2>&1
  check "storage reason text" 'grep -q "Android optimizer stopped|less than 1 GB free storage" "$D/keeper.log"'
}

test_timeout() {
  echo "=== art: timeout logs one 'stopped' line with the limit reason ==="
  reset_env
  : > "$D/slow"
  HC_ART_MAX_SEC=1 FAKE_SLOW="$D/slow" sh "$SH_ART" run >/dev/null 2>&1
  check "phase stopped" 'grep -q "^phase=stopped$" "$D/art/state"'
  check "one activity line" "[ $(count_lines) -eq 1 ]"
  check "timeout reason text" 'grep -q "Android optimizer stopped|3-hour limit reached (elapsed " "$D/keeper.log"'
}

test_no_log_early() {
  echo "=== art: busy and unsupported early exits log nothing ==="
  # unsupported
  reset_env
  : > "$D/noart"
  FAKE_NO_ART="$D/noart" sh "$SH_ART" run >/dev/null 2>&1
  check "unsupported phase" 'grep -q "^reason=unsupported$" "$D/art/state"'
  check "no line (unsupported)" "[ $(count_lines) -eq 0 ]"
  # busy: a live dexopt-like process
  reset_env
  mkdir -p "$D/dexopt"
  printf '#!/bin/sh\nsleep 30\n' > "$D/fake_dexopt"
  chmod +x "$D/fake_dexopt"
  sh "$D/fake_dexopt" &
  _dp=$!
  echo "$_dp" > "$D/dexopt/pid"
  sh "$SH_ART" run >/dev/null 2>&1
  check "busy phase" 'grep -q "^reason=busy$" "$D/art/state"'
  check "no line (busy)" "[ $(count_lines) -eq 0 ]"
  kill -9 "$_dp" 2>/dev/null
}

test_missing_klog() {
  echo "=== art: missing klog.sh does not crash or change the terminal state ==="
  reset_env
  MODDIR="$ROOT/noklog" sh "$SH_ART" run >/dev/null 2>&1
  check "phase done" 'grep -q "^phase=done$" "$D/art/state"'
  check "no activity file" '[ ! -f "$D/keeper.log" ]'
}

test_pipe_fd() {
  echo "=== art: command output goes through a pipe into \$D/out ==="
  reset_env
  sh "$SH_ART" run >/dev/null 2>&1
  check "out file has command output" 'grep -q Success "$D/art/out"'
}

reset_env
test_completed
test_failed
test_stopped_user
test_stopped_guard
test_timeout
test_no_log_early
test_missing_klog
test_pipe_fd

echo ""
echo "=== RESULTS ==="
echo "PASS: $PASS"
echo "FAIL: $FAIL"
[ "$FAIL" -eq 0 ] && exit 0 || exit 1