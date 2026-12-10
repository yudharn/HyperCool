#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# HyperCool - battery keeper: charging pause / bypass, battery history and temperature warning
#   bat_watch.sh <pause 0|1> <pause temp 0.1 C, 0 = none> <pause level %, 0 = none> <auto|bypass|cut>
#                <history 0|1> <warning 0|1> <warning temp 0.1 C> <bypass while gaming 0|1> <screen on only 0|1>
#                [name the cause 0|1] [early warning when it heats up fast 0|1]
# Checks every 20 s while a charger is plugged in and every 60 s otherwise (5 s while a charge current
# limit holds the bypass, the ROM thermal service may raise it again). A plain sleep does not wake the
# phone from deep sleep, so it only runs while the phone is awake anyway.
# Charging pause: at the temperature or level, or while a game is open, charging is stopped and comes
# back 2 C cooler (at least 2 min later), 3% lower or when the game is closed.
#   bypass = a charging switch of the kernel: the charger powers the phone, the battery is left alone
#   limit  = the charge current (or the charger level) is set to 0 / the lowest: the same, done the way
#            "simulated bypass" modules do it, for kernels without a switch
#   cut    = the charger input is cut, so the battery is used while plugged in (never while gaming)
# The switch that works is found the first time it is needed (within about 12 s the battery status must
# leave Charging or the battery current drop to 150 mA or less) and remembered in batp.node. Charging
# always comes back when the charger is unplugged, under 15%, during a battery calibration and when
# the keeper stops.
# batp.save: <node>|<normal value>|<value written>|<kind>, while charging is paused
# batp.games: the games for "bypass while gaming", one package per line (written at boot)
# bat_hist.csv: <epoch>,<level %>,<temp 0.1 C>,<plugged 0|1>,<screen on 0|1>,<paused 0|1>
export PATH=/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:"$PATH"
HC_DATA=${HC_DATA:-/data/adb/hypercool}
MODDIR=${MODDIR:-/data/adb/modules/hypercool}
HC_SYS=${HC_SYS:-/sys}
BP=${HC_BPROC:-/proc}
PS=$HC_SYS/class/power_supply
PAUSE=${1:-0}; PT=${2:-0}; PL=${3:-0}; HOW=${4:-auto}; HIST=${5:-0}; WARN=${6:-0}; WT=${7:-450}; GAME=${8:-0}; GSCR=${9:-1}
WCAUSE=${10:-1}; WRISE=${11:-0}
# low-battery mode: <on 0|1> <stage 1 level %> <stages used, e.g. 1234>; night saver: <HHMM-HHMM or 0>
LBON=${12:-0}; LBT1=${13:-20}; LBST=${14:-1234}; NSV=${15:-0}
for _a in "$PAUSE" "$PT" "$PL" "$HIST" "$WARN" "$WT" "$GAME" "$GSCR" "$WCAUSE" "$WRISE" "$LBON" "$LBT1"; do case "$_a" in ''|*[!0-9]*) exit 1 ;; esac; done
case "$HOW" in auto|bypass|limit|cut) ;; *) HOW=auto ;; esac
PIDF=$HC_DATA/bat_watch.pid
STATE=$HC_DATA/bat_watch.state
SAVE=$HC_DATA/batp.save
NODEF=$HC_DATA/batp.node
# Xiaomi night charging holds the battery at 80%: under it the charging goes on, so it is a bypass
# from 80% only. Under 80% the known switch for that case is kept apart (batp.node2)
NODEL=$HC_DATA/batp.node2; KF=$NODEF; PKF=$NODEF
NCN=$HC_SYS/class/qcom-battery/night_charging; NCL=${HC_NCL:-80}
# Xiaomi charger drivers (POCO F5 and others) without a real bypass: mtbf_current (mA) sets the charge
# current for about a minute. Kept rewritten and corrected from the measured current, the battery
# current stays near 0 mA while the charger powers the phone. Only used when it passes its check, after
# every bypass switch and current limit, before the input cut.
# batp.reg: <value>|<slope x1000>|<sign of a charging current_now: -1 or 1>|<units per mA: 1 or 1000>
MTB=$HC_SYS/class/qcom-battery/mtbf_current; REGF=$HC_DATA/batp.reg; RA=0; RM=1000; RSG=-1; RCU=1000
REGOK=0; [ -e "$MTB" ] && REGOK=1
reg_load() {
  RM=$(cut -d'|' -f2 "$REGF" 2>/dev/null); RSG=$(cut -d'|' -f3 "$REGF" 2>/dev/null); RCU=$(cut -d'|' -f4 "$REGF" 2>/dev/null)
  case "$RM" in ''|*[!0-9]*) RM=1000 ;; esac; [ "$RM" -ge 50 ] || RM=1000
  case "$RSG" in -1|1) ;; *) RSG=-1 ;; esac
  case "$RCU" in 1|1000) ;; *) RCU=1000 ;; esac
}
GAMEF=$HC_DATA/batp.games
CSV=$HC_DATA/bat_hist.csv
STEP=${HC_BSTEP:-20}; ISTEP=${HC_BSTEP_IDLE:-60}; LSTEP=${HC_BSTEP_LIM:-5}; HSTEP=${HC_BHIST:-300}
# the faster of the two while a game is running and charging (5 s on a phone)
GSTEP=$(awk -v a="$STEP" -v b="$LSTEP" 'BEGIN { print (a < b) ? a : b }' 2>/dev/null); [ -n "$GSTEP" ] || GSTEP=$LSTEP
VER=${HC_BVER:-6}; MINP=${HC_BMIN:-120}; LOW=15
[ -f "$MODDIR/common/klog.sh" ] && . "$MODDIR/common/klog.sh" || { klog() { :; }; kstop() { :; }; }
# Battery Saver owners and the low-battery changes (common/saver.sh)
if [ -f "$MODDIR/common/saver.sh" ]; then . "$MODDIR/common/saver.sh"; else LBON=0; NSV=0; fi
case "$NSV" in [0-2][0-9][0-5][0-9]-[0-2][0-9][0-5][0-9]) ;; *) NSV=0 ;; esac
case "$LBST" in ''|*[!1-4]*) LBST=1234 ;; esac

_old=$(cat "$PIDF" 2>/dev/null)
case "$_old" in ''|*[!0-9]*) ;; *)
  [ "$_old" != "$$" ] && grep -q bat_watch "/proc/$_old/cmdline" 2>/dev/null && exit 0 ;;
esac
echo $$ > "$PIDF"

# kind|node|normal|paused. Qualcomm and MediaTek kernels name their charging switches differently;
# only the ones this kernel has are tried. "@" = the value it has now, "@max" = the last charger level
NODES="bypass|$PS/battery/charging_enabled|1|0
bypass|$PS/battery/battery_charging_enabled|1|0
bypass|$HC_SYS/class/qcom-battery/battery_charging_enabled|1|0
bypass|$HC_SYS/devices/platform/charger/bypass_charger|0|1
bypass|$BP/mtk_battery_cmd/current_cmd|0 0|0 1
bypass|$HC_SYS/class/qcom-battery/charging_enabled|1|0
bypass|$HC_SYS/class/xm_power/charger/smart_charge/smart_night|0|1
bypass|$HC_SYS/class/qcom-battery/smart_chg|0|3
bypass|$HC_SYS/class/qcom-battery/night_charging|0|1
bypass|$PS/battery/charge_enabled|1|0
bypass|$PS/battery/charge_disable|0|1
bypass|$PS/battery_ext/smart_charging_interruption|0|1
bypass|$PS/battery/mmi_charging_enable|1|0
bypass|$PS/battery/op_disable_charge|0|1
bypass|$HC_SYS/devices/platform/mt-battery/disable_charger|0|1
bypass|$PS/ac/charging_enabled|1|0
bypass|$PS/dc/charging_enabled|1|0
bypass|$PS/battery/batt_slate_mode|0|1
bypass|$PS/battery/stop_charge|0|1
bypass|$PS/battery/device/Charging_Enable|1|0
bypass|$PS/chargalg/disable_charging|0|1
bypass|$PS/bq2589x_charger/enable_charging|1|0
bypass|$PS/charge_data/enable_charger|1|0
bypass|$HC_SYS/class/hw_power/charger/charge_data/enable_charger|1|0
bypass|$HC_SYS/devices/platform/huawei_charger/enable_charger|1|0
bypass|$HC_SYS/class/oplus_chg/battery/mmi_charging_enable|1|0
bypass|$HC_SYS/devices/virtual/oplus_chg/battery/mmi_charging_enable|1|0
bypass|$HC_SYS/devices/platform/soc/soc:oplus,chg_intf/oplus_chg/battery/mmi_charging_enable|1|0
bypass|$HC_SYS/devices/platform/soc/soc:oplus,chg_intf/oplus_chg/battery/chg_enable|1|0
bypass|$HC_SYS/devices/platform/soc/soc:google,charger/charge_disable|0|1
bypass|$HC_SYS/kernel/nubia_charge/charger_bypass|off|on
bypass|$HC_SYS/devices/platform/lge-unified-nodes/charging_enable|1|0
bypass|$HC_SYS/devices/platform/charger/tran_aichg_disable_charger|0|1
bypass|$HC_SYS/devices/platform/battery/CCIChargerSwitch|1|0
bypass|$BP/smb1357_disable_chrg|0|1
bypass|$PS/battery/charge_behaviour|auto|inhibit-charge
bypass|$PS/battery/charging_state|enabled|disabled
bypass|$PS/battery/charger_control|1|0
bypass|$PS/battery/disable_charging|0|1
bypass|$PS/battery/enable_charging|1|0
bypass|$PS/battery/ChargerEnable|1|0
bypass|$HC_SYS/devices/platform/battery/ChargerEnable|1|0
bypass|$HC_SYS/devices/platform/battery/Charging_Enable|1|0
bypass|$BP/driver/charger_limit_enable|0|1
bypass|$HC_SYS/class/oplus_chg/battery/charging_enable|1|0
bypass|$PS/battery/hmt_ta_charge|1|0
bypass|$PS/battery/bd_trickle_cnt|0|1
bypass|$PS/battery/restricted_charging|0|1
bypass|$HC_SYS/class/qcom-battery/batt_protect_en|0|1
bypass|$HC_SYS/class/battchg_ext/charge_disable|0|1
bypass|$HC_SYS/class/asuslib/charger_limit_en|0|1
bypass|$HC_SYS/devices/platform/lge-unified-nodes/charging_completed|0|1
bypass|$HC_SYS/kernel/debug/google_charger/chg_suspend|0|1
bypass|$HC_SYS/module/qpnp_adaptive_charge/parameters/blocking|0|1
bypass|$PS/maxfg/offmode_charger|0|1
bypass|$PS/idt/pin_enabled|1|0
limit|$PS/battery/constant_charge_current|@|0
limit|$PS/battery/fast_charge_current|@|0
limit|$PS/battery/thermal_input_current|@|0
limit|$PS/battery/charge_control_limit|@|@max
limit|$PS/charger/charge_control_limit|@|@max
limit|$PS/battery/system_temp_level|@|@max
limit|$PS/battery/siop_level|@|0
reg|$HC_SYS/class/qcom-battery/mtbf_current|@|R
cut|$PS/battery/input_suspend|0|1
cut|$HC_SYS/class/qcom-battery/input_suspend|0|1
cut|$BP/mtk_battery_cmd/en_power_path|1|0
cut|$PS/battery/battery_input_suspend|0|1
cut|$HC_SYS/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,battery_charger/force_charger_suspend|0|1
cut|$HC_SYS/class/asuslib/charging_suspend_en|0|1
cut|$HC_SYS/kernel/debug/google_charger/input_suspend|0|1
cut|$HC_SYS/class/battchg_ext/input_suspend|0|1
cut|$PS/main/input_suspend|0|1
cut|$PS/usb/input_suspend|0|1
cut|$HC_SYS/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:mmi,qti-glink-charger/force_usb_suspend|0|1"
# switches whose exact name differs per kernel (older Qualcomm PMIC charger module, Samsung-style
# battery/device): the ones this kernel has are added once, when the keeper starts
for _g in "$HC_SYS"/module/pm*_charger/parameters/disabled "$PS"/battery/device/*stop_charging; do
  [ -e "$_g" ] && NODES="$NODES
bypass|$_g|0|1"
done
GL=$(grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$' "$GAMEF" 2>/dev/null | tr '\n' ' ')
[ -n "$GL" ] || GAME=0

rd() { cat "$1" 2>/dev/null; }
# the number of charger levels of a level node: <node>_max (charge_control_limit), or
# num_system_temp_levels beside an older Qualcomm system_temp_level (its top value cuts the input,
# so the lowest charging level is one below it, as with charge_control_limit_max)
lvmax() {
  case "$1" in */system_temp_level) rd "${1%/*}/num_system_temp_levels" ;; *) rd "${1}_max" ;; esac
}
temp() {
  _t=$(rd "$PS/battery/temp")
  case "$_t" in ''|-) return 1 ;; esac
  case "${_t#-}" in *[!0-9]*) return 1 ;; esac
  [ "$_t" -gt 2000 ] && _t=$((_t / 100))
  echo "$_t"
}
level() { _l=$(rd "$PS/battery/capacity"); case "$_l" in ''|*[!0-9]*) return 1 ;; esac; echo "$_l"; }
bstatus() { rd "$PS/battery/status"; }
fmt() { awk -v t="$1" 'BEGIN { printf "%.1f C", t / 10 }'; }
# a charger is connected: any online charger supply, the USB cable (present stays 1 while the input
# is cut), or the battery itself says it is charging
plugged() {
  case "$(bstatus)" in Charging|Full) return 0 ;; esac
  for _o in "$PS"/*/online "$PS"/usb/present; do
    [ -e "$_o" ] || continue
    _n=${_o%/*}; _n=${_n##*/}
    case "$_n" in battery|bms|bat*|*gauge*|*fg*) continue ;; esac
    [ "$(rd "$_o")" = 1 ] && return 0
  done
  return 1
}
# the battery takes no charge now: not "Charging", or 150 mA or less goes in (a current limit keeps
# the status at Charging on many kernels)
no_charge() {
  case "$(bstatus)" in Charging) ;; '') return 1 ;; *) return 0 ;; esac
  _c=$(rd "$PS/battery/current_now"); _c=${_c#-}
  case "$_c" in ''|*[!0-9]*) return 1 ;; esac
  # the unit read while it charged (cur_unit) decides: 12 mA in uA (12000) is not 12000 mA
  if [ -n "$CU" ]; then _c=$((_c / CU)); elif [ "$_c" -gt 20000 ]; then _c=$((_c / 1000)); fi
  [ "$_c" -le 150 ]
}
# a battery calibration (needs one full charge) or the charger calibration of Cooler charging (measures
# the current at each charger level) runs: charging is never paused or limited meanwhile
cal() {
  grep -qE '^phase=(discharge|charge|hold)$' "$HC_DATA/bcal.state" 2>/dev/null && return 0
  _cq=$(cat "$HC_DATA/.charge_cal.lock" 2>/dev/null)
  case "$_cq" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$_cq" 2>/dev/null
}
# screen_on: read again at most every 15 s (the keeper checks every 5 s while a current limit holds)
SCR_T=0; SCR_V=0
screen_on() {
  _sn=$(date +%s)
  if [ $((_sn - SCR_T)) -lt "${HC_BSCR:-15}" ]; then [ "$SCR_V" = 1 ]; return; fi
  SCR_T=$_sn
  if screen_read; then SCR_V=1; return 0; fi
  SCR_V=0; return 1
}
screen_read() {
  _w=$(dumpsys power </dev/null 2>/dev/null | sed -n 's/.*mWakefulness=\([A-Za-z]*\).*/\1/p' | head -n 1)
  case "$_w" in Awake) return 0 ;; Asleep|Dozing|Dreaming) return 1 ;; esac
  for _b in "$HC_SYS"/class/backlight/*/brightness "$HC_SYS"/class/leds/lcd-backlight/brightness; do
    [ -e "$_b" ] || continue
    _v=$(rd "$_b"); case "$_v" in ''|*[!0-9]*) continue ;; esac
    [ "$_v" -gt 0 ] && return 0
    return 1
  done
  return 0
}
# a game of the list is open: one of its processes is in the foreground or visible (oom_score_adj 100
# or lower; a game left in the background is cached at 900 and up). Prints the game
game_now() {
  # shellcheck disable=SC2086
  [ -n "$(pidof $GL 2>/dev/null)" ] || return 1
  for _gp in $GL; do
    for _gi in $(pidof "$_gp" 2>/dev/null); do
      _ga=$(rd "/proc/$_gi/oom_score_adj")
      case "$_ga" in ''|*[!0-9-]*) echo "$_gp"; return 0 ;; esac
      [ "$_ga" -le 100 ] && { echo "$_gp"; return 0; }
    done
  done
  return 1
}
wr() {
  [ -e "$1" ] || return 1
  chmod u+w "$1" 2>/dev/null
  { echo "$2" > "$1"; } 2>/dev/null
}
# wrn: puts a normal value back. Xiaomi smart_chg only lets go reliably when 2 (navigation mode, not active)
# is written first and 0 about 3 s later (MiBypassCharge, Redmi K70); a plain 0 can stay held
wrn() {
  [ "$1" = "$SCN" ] && [ -e "$1" ] && { wr "$1" 2; sleep 3; wr "$1" 0; return; }
  wr "$1" "$2"
}
# battery current as a signed number in mA (current_now is uA on most kernels, mA on some; a charging
# current read just before the switch tells which: "cur_unit <raw while charging>" sets CU)
CU=""
# A small reading (under 20000) is uA or mA: voltage_now tells (uV ~ 4000000, mV ~ 4000)
cur_unit() {
  _cr=${1#-}; case "$_cr" in ''|*[!0-9]*) return ;; esac
  if [ "$_cr" -gt 20000 ]; then CU=1000; return; fi
  _cv=$(rd "$PS/battery/voltage_now"); case "$_cv" in ''|*[!0-9]*) _cv=0 ;; esac
  if [ "$_cv" -gt 100000 ]; then CU=1000; elif [ "$_cv" -ge 2000 ] || [ "$_cr" -ge 50 ]; then CU=1; fi
}
cur_ma() { _cr=$(rd "$PS/battery/current_now"); case "${_cr#-}" in ''|*[!0-9]*) return 1 ;; esac; echo $((_cr / ${CU:-1000})); }
# the switch stopped the charging but the phone now runs on the battery: 250 mA or more still flows
# (out of the battery: no_charge already made sure it does not go in), in two readings. A real bypass
# leaves the battery at about 0 mA. $1 = current (mA) while charging, only to know the unit is right
drains() {
  case "${1#-}" in ''|*[!0-9]*) return 1 ;; esac
  [ "${1#-}" -ge 50 ] || return 1
  _dh=0; _di=0
  # up to 3 readings, 2 s apart; a reading that fails is just not counted
  while [ "$_di" -lt 3 ] && [ "$_dh" -lt 2 ]; do
    [ "$_di" -gt 0 ] && sleep 2
    _di=$((_di + 1))
    _dc=$(cur_ma) || continue
    # some kernels give the current without a sign: the size alone decides
    [ "${_dc#-}" -ge "${2:-250}" ] && _dh=$((_dh + 1))
  done
  [ "$_dh" -ge 2 ]
}
# same <value read> <value>: a node that reads back in another format (some /proc switches print a
# text) counts as the same, the battery status decides then
same() {
  _sv=$(echo "$1" | tr -s ' \t\n' '   ' | sed 's/^ *//; s/ *$//')
  case "$_sv" in *[!0-9\ ]*) return 0 ;; esac
  [ "$_sv" = "$2" ]
}
# write-only switches: they read back a status, not the value written (Xiaomi smart_chg shows the
# charging modes that are on), so only the charge current tells whether they work
WONLY=" $HC_SYS/class/qcom-battery/smart_chg "
wo() { case "$WONLY" in *" $1 "*) return 0 ;; esac; return 1; }
# took <node> <value>: the value written is what the node holds now
took() { wo "$1" && return 0; same "$(rd "$1")" "$2"; }

# ---------------------------------------------------------------- charging pause
PAUSED=0; PNODE=""; PNORM=""; PVAL=""; PKIND=""; PSINCE=0; PWHY=""; NPAUSE=0; POK=$PAUSE; BAD=" "
# ---------------------------------------------------------------- Cooler charging level
# the charger thermal level Cooler charging set at boot: put back while charging when something sets a
# looser one (a lower number: mi_thermald, the charger driver after a replug, the end of a pause).
# A stricter level (higher number, mi_thermald when hot) is left alone
# Kernels without charger levels: the charge current limit (CMN) is held at or under CMT the same way
CCN=$(cat "$HC_DATA/charge_cool.node" 2>/dev/null); CCN=${CCN:-$PS/battery/charge_control_limit}
case "$CCN" in /sys/*) CCN=$HC_SYS${CCN#/sys} ;; esac
CCL=$(cat "$HC_DATA/charge_cool.level" 2>/dev/null); case "$CCL" in ''|*[!0-9]*) CCL="" ;; esac
[ -e "$CCN" ] || CCL=""
CMN=""; CMT=""; CMO=""
[ -s "$HC_DATA/charge_cool.ma" ] && IFS='|' read -r CMN CMO CMT < "$HC_DATA/charge_cool.ma"
case "$CMN" in /sys/*) CMN=$HC_SYS${CMN#/sys} ;; esac
case "$CMT" in ''|*[!0-9]*) CMN="" ;; esac
[ -n "$CMN" ] && [ -e "$CMN" ] || { CMN=""; CMT=""; }
# CCG: the limit is held now (1) or let go while the battery is cool (0), see charge_cool_temp; empty until
# the first reading, which decides by the temperature itself (held only from charge_cool_temp up)
CCG=""
cc_tick() {
  [ -n "$CMN" ] && [ ! -s "$HC_DATA/charge_cool.ma" ] && { CMN=""; CMT=""; }
  [ -n "$CCL$CMN" ] || return 0
  plugged || return 0
  cal && return 0
  # Only when warm (charge_cool_temp, C; 0 = always): the limit is held from that temperature up and let go
  # 2 C under it, so charging slows down first and the pause only comes if it keeps heating. Only a value
  # this keeper wrote is taken back (a stricter one from the thermal service stays); an unreadable
  # temperature leaves the limit held. Read live from the config, like the other keepers do
  _cct=$(sed -n 's/^charge_cool_temp=//p' "$HC_DATA/config.conf" 2>/dev/null | tail -n 1 | tr -d '\r')
  case "$_cct" in ''|*[!0-9]*) _cct=0 ;; esac
  if [ "$_cct" -gt 0 ]; then
    _cct=$((_cct * 10)); _ct=$(temp) || _ct=""
    if [ -n "$_ct" ]; then
      if [ "$_ct" -ge "$_cct" ]; then CCG=1; elif [ "$_ct" -le $((_cct - 20)) ] || [ -z "$CCG" ]; then CCG=0; fi
    fi
    CCG=${CCG:-1}
    if [ "$CCG" = 0 ]; then
      if [ -n "$CMN" ] && [ -n "$CMO" ] && ! { [ "$PAUSED" = 1 ] && [ "$PNODE" = "$CMN" ]; } && [ "$(rd "$CMN")" = "$CMT" ]; then wr "$CMN" "$CMO"; fi
      if [ -n "$CCL" ] && ! { [ "$PAUSED" = 1 ] && [ "$PNODE" = "$CCN" ]; } && [ "$(rd "$CCN")" = "$CCL" ]; then wr "$CCN" 0; fi
      return 0
    fi
  else
    CCG=1
  fi
  if [ -n "$CMN" ] && ! { [ "$PAUSED" = 1 ] && [ "$PNODE" = "$CMN" ]; }; then
    _cv=$(rd "$CMN"); case "$_cv" in ''|*[!0-9]*) ;; *) [ "$_cv" -gt "$CMT" ] && wr "$CMN" "$CMT" ;; esac
  fi
  [ -n "$CCL" ] || return 0
  # the pause itself uses this node now
  [ "$PAUSED" = 1 ] && [ "$PNODE" = "$CCN" ] && return 0
  _cv=$(rd "$CCN"); case "$_cv" in ''|*[!0-9]*) return 0 ;; esac
  [ "$_cv" -lt "$CCL" ] && wr "$CCN" "$CCL"
  return 0
}

# CUTLIKE: switches named bypass / limit that, here, left the phone running on the battery
CUTLIKE=" "
PMISS=0
GLOW=0
CCF=0
OFFT=0; OFFN=""; OFFC=0; OFFL=0; OFFW=${HC_BOFFW:-600}
CUTT=$(date +%s)
PLOGGED=""; CUTWAIT=0; HT=0; HTS=0; HLV=0; HG=0; GNAME=""; NGAME=0
# candidates in the order to try: the switch that worked before first. $1 = 1: no input cut
cands() {
  _k=$(cut -d'|' -f2 "$KF" 2>/dev/null)
  # auto: a remembered cut switch does not go ahead of the bypass ones (it is the last resort)
  [ "$HOW" = auto ] && [ "$(cut -d'|' -f1 "$KF" 2>/dev/null)" = cut ] && _k=""
  # nor a remembered current regulation while a bypass switch added later was never tried
  sc_new && [ "$(cut -d'|' -f1 "$KF" 2>/dev/null)" = reg ] && _k=""
  sc_first && [ "$_k" = "$NCN" ] && _k=""
  { [ -n "$_k" ] && echo "$NODES" | grep -F "|$_k|"; echo "$NODES"; } | awk -F'|' -v h="$HOW" -v nc="${1:-0}" '
    !s[$2]++ && (h == "auto" || (h == "bypass" && $1 != "cut") || h == $1 || (h == "limit" && $1 == "reg")) && !(nc == 1 && $1 == "cut") { print }'
}
# batp.node: <kind>|<node>|ok|<way picked>|2|<kernel release> once a switch passed the full check. It
# is then used at once at every pause, with no check (only that the value took). Another way picked
# in the settings, a new kernel or a switch that no longer stops the charging (pause_tick) start the
# full check again
# battery charge current in mA, positive while charging (sign and unit found by reg_try)
chg_ma() { _x=$(rd "$PS/battery/current_now"); case "${_x#-}" in ''|*[!0-9]*) return 1 ;; esac; echo $((RSG * _x / RCU)); }
# mean charge current over $1 s while $2 is written to mtbf_current every second
reg_avg() {
  _ri=0; _rs=0; _rn=0
  while [ "$_ri" -lt "$1" ]; do
    wr "$MTB" "$2"; sleep 1; _ri=$((_ri + 1))
    _rc=$(chg_ma) && { _rs=$((_rs + _rc)); _rn=$((_rn + 1)); }
  done
  [ "$_rn" -gt 0 ] || return 1
  echo $((_rs / _rn))
}
# measure how the charge current follows mtbf_current, set it for about 0 mA and check that it holds:
# prints <value>|<slope x1000>, or fails (the value before is put back)
reg_try() {
  # the sign and unit of a charging current_now (200 mA at least), read before any switch was tried
  _x=$R0X; case "${_x#-}" in ''|*[!0-9]*) return 1 ;; esac
  if [ "${_x#-}" -gt 20000 ]; then RCU=1000; else RCU=1; fi
  [ $((${_x#-} / RCU)) -ge 200 ] || return 1
  if [ "$_x" -lt 0 ]; then RSG=-1; else RSG=1; fi
  # 0 = no limit, the driver's own value. Anything else here was left by another tool or an older
  # keeper: never taken as the normal value, or the charging would stay limited after the pause
  _ro=0
  # measured before (batp.reg, same sign and unit): that value is checked first. A hot battery can have
  # the ROM hold the current under what 600 / 1200 need, and then nothing can be measured again
  _sv=$(cut -d'|' -f1 "$REGF" 2>/dev/null); _sm=$(cut -d'|' -f2 "$REGF" 2>/dev/null)
  case "$_sv$_sm" in ''|*[!0-9]*) ;; *)
    if [ "$_sm" -ge 50 ] && [ "$(cut -d'|' -f3 "$REGF")" = "$RSG" ] && [ "$(cut -d'|' -f4 "$REGF")" = "$RCU" ]; then
      echo "$MTB|$_ro|$_sv|reg" > "$SAVE"
      _ra=$(reg_avg 6 "$_sv") || _ra=999
      if [ "${_ra#-}" -le 150 ] && [ "$(bstatus)" != Discharging ]; then echo "$_ro|$_sv|$_sm"; return 0; fi
    fi ;;
  esac
  echo "$MTB|$_ro|600|reg" > "$SAVE"
  _r1=$(reg_avg 8 600) && _r2=$(reg_avg 8 1200) || { wr "$MTB" "$_ro"; rm -f "$SAVE"; return 1; }
  _rm=$(( (_r2 - _r1) * 1000 / 600 ))
  # the current does not follow it: no use here
  [ "$_rm" -ge 50 ] || { wr "$MTB" "$_ro"; rm -f "$SAVE"; return 1; }
  _rv=$((600 - _r1 * 1000 / _rm)); [ "$_rv" -lt 1 ] && _rv=1; [ "$_rv" -gt 3000 ] && _rv=3000
  _ra=$(reg_avg 6 "$_rv") || _ra=999
  _re=$((0 - _ra)); if [ "$_re" -gt 40 ] || [ "$_re" -lt -40 ]; then
    _rv=$((_rv + _re * 1000 / _rm)); [ "$_rv" -lt 1 ] && _rv=1; [ "$_rv" -gt 3000 ] && _rv=3000
    _ra=$(reg_avg 6 "$_rv") || _ra=999
  fi
  if [ "${_ra#-}" -gt 150 ] || [ "$(bstatus)" = Discharging ]; then wr "$MTB" "$_ro"; rm -f "$SAVE"; return 1; fi
  echo "$MTB|$_ro|$_rv|reg" > "$SAVE"; echo "$_rv|$_rm|$RSG|$RCU" > "$REGF"
  echo "$_ro|$_rv|$_rm"
}
# while paused on it: written again every tick, corrected when the current is 40 mA off 0
reg_tick() {
  wr "$PNODE" "$PVAL"
  _rc=$(chg_ma) || return 0
  RA=$(( (RA * 2 + _rc) / 3 ))
  _re=$((0 - RA))
  if [ "$_re" -gt 40 ] || [ "$_re" -lt -40 ]; then
    # up slowly (150 a step), down fast (500): too much charge current is what heats
    _rs=$((_re * 700 / RM)); [ "$_rs" -gt 150 ] && _rs=150; [ "$_rs" -lt -500 ] && _rs=-500
    _rv=$((PVAL + _rs)); [ "$_rv" -lt 1 ] && _rv=1; [ "$_rv" -gt 3000 ] && _rv=3000
    if [ "$_rv" != "$PVAL" ]; then PVAL=$_rv; wr "$PNODE" "$PVAL"; echo "$PNODE|$PNORM|$PVAL|reg" > "$SAVE"; fi
  fi
}
# night charging can not hold the battery now (under 80%)
gate() {
  [ "$HOW" != cut ] && [ -e "$NCN" ] || return 1
  case "$BAD" in *" $NCN "*) return 1 ;; esac
  _gl=$(level) || return 1
  [ "$_gl" -lt "$NCL" ]
}
# Xiaomi's smart_chg (charging while navigating) is a real bypass added after mtbf_current: a phone that
# remembers mtbf_current tries it once at the next full check (batp.sc marks it as tried)
SCN=$HC_SYS/class/qcom-battery/smart_chg; SCF=$HC_DATA/batp.sc
sc_new() { [ -e "$SCN" ] && [ ! -f "$SCF" ] && [ "$HOW" != cut ]; }
# smart_chg goes ahead of night_charging at every level (night_charging can make the charger drop off and
# renegotiate): a remembered night_charging is not used while smart_chg is there and has not failed its
# check on this phone twice (batp.scbad counts); where smart_chg does not hold, night_charging is used
SCB=$HC_DATA/batp.scbad
sc_first() { [ -e "$SCN" ] && [ "$(cat "$SCB" 2>/dev/null)" != 2 ] && [ "$HOW" != cut ] && case "$BAD" in *" $SCN "*) false ;; *) true ;; esac; }
bootid() { cat /proc/sys/kernel/random/boot_id 2>/dev/null; }
# a switch other than the input cut is there on this phone
alt_sw() { for _an in $(cands 0 | awk -F'|' '$1 != "cut" { print $2 }'); do [ -e "$_an" ] && return 0; done; return 1; }
# KANY=1: a switch found on another kernel release is taken too (no check possible now)
known() {
  case "$(cut -d'|' -f3-5 "$KF" 2>/dev/null)" in "ok|$HOW|2"|"ok|$HOW|3") ;; *) return 1 ;; esac
  [ "${KANY:-0}" = 1 ] || [ "$(cut -d'|' -f6- "$KF" 2>/dev/null)" = "$(uname -r 2>/dev/null)" ] || return 1
  _rk=$(cut -d'|' -f1 "$KF"); _rn=$(cut -d'|' -f2 "$KF")
  # Auto: an input cut found by an older check (format 2) may come from a check made while the ROM had
  # already cut the current down (hot battery): checked once more
  [ "$HOW" = auto ] && [ "$_rk" = cut ] && [ "$(cut -d'|' -f5 "$KF")" != 3 ] && return 1
  # Auto: the input cut is the last resort. Picked because the other switches failed once (heat, the
  # firmware busy), it is kept for that boot only; after a reboot the others are tried again
  # (also when the current is too low to check: the ROM holds it near 0 anyway, the check waits)
  [ "$HOW" = auto ] && [ "$_rk" = cut ] && [ "$(cat "$KF.boot" 2>/dev/null)" != "$(bootid)" ] && alt_sw && return 1
  # and in the same boot the other switches get a new try every 30 minutes (what failed may have been
  # the heat or a busy firmware): the input cut stays the very last resort
  if [ "$HOW" = auto ] && [ "$_rk" = cut ] && [ $(( $(date +%s) - CUTT )) -ge 1800 ] && alt_sw; then BAD=" "; return 1; fi
  [ "${KANY:-0}" = 1 ] || { [ "$_rk" = reg ] && sc_new && return 1; }
  [ "${KANY:-0}" = 1 ] || { [ "$_rn" = "$NCN" ] && sc_first && return 1; }
  [ -n "$_rn" ] && [ -e "$_rn" ] || return 1
  case "$BAD" in *" $_rn "*) return 1 ;; esac
  return 0
}
known_on() {
  known || return 1
  [ "${1:-0}" = 1 ] && [ "$_rk" = cut ] && return 1
  if [ "$_rk" = reg ]; then
    [ "$REGOK" = 1 ] || return 1
    _rv=$(cut -d'|' -f1 "$REGF" 2>/dev/null)
    case "$_rv" in ''|*[!0-9]*) return 1 ;; esac
    reg_load
    _nv=0
    echo "$_rn|$_nv|$_rv|reg" > "$SAVE"
    wr "$_rn" "$_rv" || { rm -f "$SAVE"; return 1; }
    PKIND=reg; PNODE=$_rn; PNORM=$_nv; PVAL=$_rv; PKF=$KF; RA=0
    PAUSED=1; PSINCE=$(date +%s); NPAUSE=$((NPAUSE + 1)); PMISS=0
    return 0
  fi
  _ln=$(echo "$NODES" | grep -F "|$_rn|" | head -n 1); [ -n "$_ln" ] || return 1
  _nv=$(echo "$_ln" | cut -d'|' -f3); _pv=$(echo "$_ln" | cut -d'|' -f4); _cur=$(rd "$_rn")
  if [ "$_nv" = @ ]; then
    case "$_cur" in ''|*[!0-9]*) return 1 ;; 0) [ "$_pv" = @max ] || return 1 ;; esac
    _nv=$_cur
  fi
  if [ "$_pv" = @max ]; then
    _mx=$(lvmax "$_rn"); case "$_mx" in ''|*[!0-9]*) return 1 ;; esac
    _pv=$((_mx - 1)); [ "$_nv" -ge "$_pv" ] && return 1
  fi
  case "$_cur" in *[!0-9\ ]*) ;; *) wo "$_rn" || { same "$_cur" "$_pv" && return 1; } ;; esac
  echo "$_rn|$_nv|$_pv|$_rk" > "$SAVE"
  wr "$_rn" "$_pv" && took "$_rn" "$_pv" || { wrn "$_rn" "$_nv"; rm -f "$SAVE"; return 1; }
  PKIND=$_rk; PNODE=$_rn; PNORM=$_nv; PVAL=$_pv; PKF=$KF
  PAUSED=1; PSINCE=$(date +%s); NPAUSE=$((NPAUSE + 1)); PMISS=0
  return 0
}
pause_on() {
  echo "$NODES" | while IFS='|' read -r _ki _n _nv _pv; do [ -e "$_n" ] && echo x; done | grep -q x || return 1
  KF=$NODEF; gate && KF=$NODEL
  known_on "$1" && return 0
  # the full check found only a cut (Auto tries the bypass switches first): no bypass for games
  [ "${1:-0}" = 1 ] && [ "$HOW" != cut ] && known && [ "$_rk" = cut ] && return 2
  # the charging current now, to tell a real bypass from a switch that only stops the charging
  _rc=$(rd "$PS/battery/current_now"); R0X=$_rc; cur_unit "$_rc"; _c0=$(cur_ma) || { sleep 1; _c0=$(cur_ma); }
  # under 300 mA (the ROM's thermal limit on a hot battery, a weak charger) every switch looks like it
  # stops the charging and none can be measured: a wrong one would be taken and the right one dropped.
  # A switch found before (also on another kernel) is used as it is; else the check waits (return 3)
  case "${_c0#-}" in ''|*[!0-9]*) _c0=0 ;; esac
  if [ "${_c0#-}" -lt 300 ]; then
    KANY=1; known_on "$1"; _kr=$?; KANY=0
    [ "$_kr" = 0 ] && return 0
    return 3
  fi
  _cl=$(cands "$1")
  _tmp=$(echo "$_cl" | while IFS='|' read -r _ki _n _nv _pv; do
    [ -n "$_n" ] && [ -e "$_n" ] || continue
    case "$BAD$CUTLIKE" in *" $_n "*) continue ;; esac
    [ "$_n" = "$NCN" ] && gate && continue
    if [ "$_ki" = reg ]; then
      [ "$REGOK" = 1 ] || continue
      if _rr=$(reg_try); then echo "ok|reg|$_n|${_rr%%|*}|$(echo "$_rr" | cut -d'|' -f2)"; break; fi
      echo "bad|$_n"; continue
    fi
    _cur=$(rd "$_n")
    if [ "$_nv" = @ ]; then
      # a current / level limit: what it is now comes back afterwards. A current at 0 = the ROM limits
      # it; a charger level (charge_control_limit) at 0 is just no limit
      case "$_cur" in ''|*[!0-9]*) continue ;; 0) [ "$_pv" = @max ] || continue ;; esac
      _nv=$_cur
    fi
    if [ "$_pv" = @max ]; then
      _mx=$(lvmax "$_n"); case "$_mx" in ''|*[!0-9]*) continue ;; esac
      [ "$_mx" -gt 1 ] || continue
      _pv=$((_mx - 1)); [ "$_nv" -ge "$_pv" ] && continue
    fi
    # already at the paused value: the ROM or another tool holds it, not ours to take over
    case "$_cur" in *[!0-9\ ]*) ;; *) wo "$_n" || { same "$_cur" "$_pv" && continue; } ;; esac
    # recorded before the write: a keeper stopped in the middle still puts it back
    echo "$_n|$_nv|$_pv|$_ki" > "$SAVE"
    wr "$_n" "$_pv" || { rm -f "$SAVE"; echo "bad|$_n"; continue; }
    if ! took "$_n" "$_pv"; then wrn "$_n" "$_nv"; rm -f "$SAVE"; echo "bad|$_n"; continue; fi
    # two readings in a row: one read can catch the driver between two states
    _i=0; _okp=0; _hit=0
    while [ "$_i" -lt "$VER" ]; do
      if no_charge; then _hit=$((_hit + 1)); [ "$_hit" -ge 2 ] && { _okp=1; break; }; else _hit=0; fi
      sleep 2; _i=$((_i + 1))
    done
    # a switch that left the battery discharging cut the charger input or only stopped the charging,
    # whatever its name says: the phone runs on the battery. Auto and Bypass only look on for a real
    # bypass or current limit first (Auto keeps it as the last resort); while gaming it is never used
    # (OPPO / realme show "Discharging" in a real bypass too: the current decides, 100 mA there)
    _dt=250; [ "$(bstatus)" = Discharging ] && _dt=100
    if [ "$_okp" = 1 ] && [ "$_ki" != cut ] && drains "$_c0" "$_dt"; then
      if [ "$HOW" = cut ]; then
        _ki="cut"
      else
        wrn "$_n" "$_nv"; rm -f "$SAVE"; echo "cutlike|$_n|$_nv|$_pv"; continue
      fi
    fi
    if [ "$_okp" = 1 ]; then echo "ok|$_ki|$_n|$_nv|$_pv"; break; fi
    # the battery still charges: this switch does nothing on this phone
    wrn "$_n" "$_nv"; rm -f "$SAVE"; echo "bad|$_n"
  done)
  for _b in $(echo "$_tmp" | sed -n 's/^bad|//p'); do BAD="$BAD$_b "; [ "$_b" = "$SCN" ] && { [ -f "$SCB" ] && echo 2 > "$SCB" || echo 1 > "$SCB"; }; done
  for _b in $(echo "$_tmp" | sed -n 's/^cutlike|\([^|]*\)|.*/\1/p'); do CUTLIKE="$CUTLIKE$_b "; done
  _ok=$(echo "$_tmp" | grep '^ok|' | head -n 1)
  # no real bypass and no input cut here: Auto, outside a game, takes such a switch as the cut
  if [ -z "$_ok" ] && [ "$HOW" = auto ] && [ "${1:-0}" != 1 ] && [ "$CUTLIKE" != " " ]; then
    for _b in $CUTLIKE; do
      _ln=$(echo "$NODES" | grep -F "|$_b|" | head -n 1); [ -n "$_ln" ] || continue
      _nv=$(echo "$_ln" | cut -d'|' -f3); _pv=$(echo "$_ln" | cut -d'|' -f4)
      [ "$_nv" = @ ] && { _nv=$(rd "$_b"); case "$_nv" in ''|*[!0-9]*|0) continue ;; esac; }
      if [ "$_pv" = @max ]; then _mx=$(lvmax "$_b"); case "$_mx" in ''|*[!0-9]*) continue ;; esac; _pv=$((_mx - 1)); fi
      echo "$_b|$_nv|$_pv|cut" > "$SAVE"
      wr "$_b" "$_pv" && took "$_b" "$_pv" && { _ok="ok|cut|$_b|$_nv|$_pv"; break; }
      wrn "$_b" "$_nv"; rm -f "$SAVE"
    done
  fi
  # smart_chg was in this full check (or an earlier switch passed): not tried again for mtbf_current
  [ -e "$SCN" ] && : > "$SCF"
  [ -n "$_ok" ] || return 2
  PKIND=$(echo "$_ok" | cut -d'|' -f2); PNODE=$(echo "$_ok" | cut -d'|' -f3)
  PNORM=$(echo "$_ok" | cut -d'|' -f4); PVAL=$(echo "$_ok" | cut -d'|' -f5)
  echo "$PNODE|$PNORM|$PVAL|$PKIND" > "$SAVE"
  echo "$PKIND|$PNODE|ok|$HOW|3|$(uname -r 2>/dev/null)" > "$KF"; PKF=$KF
  if [ "$PKIND" = cut ]; then bootid > "$KF.boot"; CUTT=$(date +%s); else rm -f "$KF.boot"; fi
  [ "$PKIND" = reg ] && { RA=0; reg_load; }
  PAUSED=1; PSINCE=$(date +%s); NPAUSE=$((NPAUSE + 1)); PMISS=0
  return 0
}
pause_off() {
  [ "$PAUSED" = 1 ] || return 0
  _pn=$PNORM
  # the value that held 0 mA is the start of the next pause
  # (not a value at the end of the range: that was a correction running into the limit, not a hold)
  if [ "$PKIND" = reg ]; then
    [ "$PVAL" -gt 1 ] 2>/dev/null && [ "$PVAL" -lt 3000 ] && echo "$PVAL|$RM|$RSG|$RCU" > "$REGF"
    _pn=0
  fi
  # back to Cooler charging's level, not to a looser one read when the pause began
  [ "$PNODE" = "$CCN" ] && [ -n "$CCL" ] && case "$_pn" in ''|*[!0-9]*) ;; *) [ "$_pn" -lt "$CCL" ] && _pn=$CCL ;; esac
  [ "$PNODE" = "$CMN" ] && case "$_pn" in ''|*[!0-9]*) ;; *) [ "$_pn" -gt "$CMT" ] && _pn=$CMT ;; esac
  wrn "$PNODE" "$_pn"
  took "$PNODE" "$_pn" || wr "$PNODE" "$_pn"
  rm -f "$SAVE"
  PAUSED=0
  # the firmware can drop the thermal level when a mode ends: Cooler charging's level at once, then
  # looked at every few seconds for a minute
  CCF=$(date +%s); cc_tick
}
short() { echo "${1#"$HC_SYS"/class/}" | sed "s#^$BP/##"; }
how_txt() {
  case "$PKIND" in
    bypass) echo "the charger powers the phone" ;;
    limit) echo "charge current held at the lowest, the charger powers the phone" ;;
    reg) echo "charge current kept near 0 mA, the charger powers the phone" ;;
    *) echo "charger input off, the battery is used" ;;
  esac
}
dur() { _d=$(( $(date +%s) - $1 )); if [ "$_d" -lt 90 ]; then echo "$_d s"; else echo "$(( (_d + 30) / 60 )) min"; fi; }

pause_tick() {
  [ "$POK" = 1 ] || return 0
  _now=$(date +%s)
  # never paused: no charger, battery calibration, low battery
  _sw=""
  if ! plugged; then _sw=unplug; elif cal; then _sw=calib; elif [ "${_l:-100}" -le "$LOW" ]; then _sw=low; fi
  if [ -n "$_sw" ]; then
    HT=0; HLV=0; HG=0
    if [ "$PAUSED" = 1 ]; then
      _pk=$PKIND; _pw=$PWHY; _ps=$PSINCE; _pnd=$PNODE
      pause_off
      case "$_sw" in
        low) klog battery "Charging resumed" "battery at ${_l}%, under ${LOW}%" ;;
        calib) klog battery "Charging resumed" "a battery or charger calibration started" ;;
        # a cut charger input can look unplugged: wait 5 min before the next pause
        unplug) [ "$_pk" = cut ] && CUTWAIT=$((_now + 300))
                if [ "$_pw" = game ]; then klog battery "Bypass ended" "charger unplugged after $(dur "$_ps")"
                # a bypass switch that makes the charger look unplugged shows here (or the cable came out)
                elif [ "$_pk" != cut ]; then klog battery "Charging pause ended" "the charger was unplugged or went offline after $(dur "$_ps") ($(short "$_pnd"))"; fi
                [ "$_pk" != cut ] && { OFFT=$_now; OFFN=$_pnd; } ;;
      esac
    fi
    [ "$_sw" = unplug ] && PLOGGED=""
    # unplugged for longer than a renegotiation: you took the cable out
    [ "$OFFT" -gt 0 ] && [ $((_now - OFFT)) -gt 15 ] && OFFT=0
    return 0
  fi
  # the charger came back within 15 s of going offline during a pause: that is the switch dropping the
  # charger (renegotiation), not you unplugging it. The second time this boot it is not used any more
  # (a switch that keeps the charger online is looked for); the input cut stays the last resort
  if [ "$OFFT" -gt 0 ]; then
    if [ $((_now - OFFT)) -le 15 ]; then
      # two drops count together only when they are close in time (a cable moved twice days apart is not a bad switch)
      [ $((_now - OFFL)) -gt "$OFFW" ] && OFFC=0
      OFFC=$((OFFC + 1)); OFFL=$_now
      if [ "$OFFC" -ge 2 ]; then
        BAD="$BAD$OFFN "; OFFC=0
        [ "$(cut -d'|' -f2 "$NODEF" 2>/dev/null)" = "$OFFN" ] && rm -f "$NODEF"
        [ "$(cut -d'|' -f2 "$NODEL" 2>/dev/null)" = "$OFFN" ] && rm -f "$NODEL"
        klog battery "Charging switch checked again" "$(short "$OFFN") made the charger go offline twice, another switch is used"
      fi
    fi
    OFFT=0
  fi
  # what holds the pause: temperature (until 2 C cooler, 2 min at least), level (until 3% lower), game
  if [ "$PT" -gt 0 ] && [ -n "$_t" ]; then
    if [ "$_t" -ge "$PT" ]; then [ "$HT" = 0 ] && HTS=$_now; HT=1
    elif [ "$HT" = 1 ] && [ "$_t" -le $((PT - 20)) ] && [ $((_now - HTS)) -ge "$MINP" ]; then HT=0; fi
  else
    # temperature not readable: never keep charging paused for the temperature blind
    HT=0
  fi
  if [ "$PL" -gt 0 ] && [ -n "$_l" ]; then
    if [ "$_l" -ge "$PL" ]; then HLV=1; elif [ "$_l" -le $((PL - 3)) ]; then HLV=0; fi
  else
    HLV=0
  fi
  HG=0
  if [ "$GAME" = 1 ] && _g=$(game_now); then
    { [ "$GSCR" = 0 ] || screen_on; } && { HG=1; GNAME=$_g; }
  fi
  if [ "$PAUSED" = 1 ]; then
    # a cut input is only for the temperature and the level: while gaming the battery would drain
    if [ "$HT" = 1 ] || [ "$HLV" = 1 ] || { [ "$HG" = 1 ] && [ "$PKIND" != cut ]; }; then
      if [ "$HT" = 1 ]; then PWHY=temp; elif [ "$HLV" = 1 ]; then PWHY=level; else PWHY=game; fi
      # put back by the ROM, its thermal service or the charger driver: write it again
      if [ "$PKIND" = reg ]; then
        reg_tick
        # 300 mA or more off 0 for 6 looks in a row: it no longer holds
        if [ $((_now - PSINCE)) -lt 30 ] || [ "${RA#-}" -lt 300 ]; then PMISS=0; else PMISS=$((PMISS + 1)); fi
      elif wo "$PNODE"; then
        # nothing to read back: when the charging comes back it is switched off and on again (the
        # firmware can drop the mode on its own, writing the same value again is then ignored)
        # (once, at the first look that sees it charging: the firmware needs a few seconds to take it)
        if [ "$PMISS" = 0 ] && [ $((_now - PSINCE)) -ge 10 ] && ! no_charge; then wr "$PNODE" 2; sleep 1; wr "$PNODE" "$PNORM"; sleep 1; wr "$PNODE" "$PVAL"; CCF=$_now; cc_tick; fi
      else
        took "$PNODE" "$PVAL" || wr "$PNODE" "$PVAL"
      fi
      # the known switch no longer stops the charging (3 looks in a row): forget it, check again
      # (after 10 s: a driver can take a few seconds to cut the current)
      if [ "$PKIND" = reg ]; then :; elif no_charge || [ $((_now - PSINCE)) -lt 10 ]; then PMISS=0; else PMISS=$((PMISS + 1)); fi
      if [ "$PMISS" -ge 3 ] && { [ "$PKIND" != reg ] || [ "$PMISS" -ge 6 ]; }; then
        _bn=$PNODE; pause_off; PMISS=0
        # night charging under 80% charges again: not broken, the switch for under 80% is used next
        if [ "$_bn" = "$NCN" ] && gate; then :; else
          BAD="$BAD$_bn "; rm -f "$PKF"
          klog battery "Charging switch checked again" "$(short "$_bn") no longer stopped the charging"
        fi
      fi
      return 0
    fi
    _pw=$PWHY; _ps=$PSINCE
    pause_off
    case "$_pw" in
      temp) if [ -n "$_t" ]; then klog battery "Charging resumed" "$(fmt "$_t") after $(dur "$_ps")"
            else klog battery "Charging resumed" "battery temperature not readable"; fi ;;
      game) if [ "$GAME" = 1 ] && [ -n "$(game_now)" ]; then _gw="screen off"; else _gw="game closed or in the background"; fi
            klog battery "Bypass ended" "$_gw after $(dur "$_ps")" ;;
    esac
    return 0
  fi
  _why=""
  [ "$HT" = 1 ] && _why=temp
  [ -z "$_why" ] && [ "$HLV" = 1 ] && _why=level
  # no bypass for games under 80% (night charging only): tried again from 80%
  [ -z "$_why" ] && [ "$HG" = 1 ] && ! { [ "$GLOW" = 1 ] && gate; } && _why=game
  [ -n "$_why" ] || return 0
  [ "$_why" != game ] && [ "$_now" -lt "$CUTWAIT" ] && return 0
  # not charging anyway (full, or the ROM's own limit): nothing to pause
  [ "$(bstatus)" = Charging ] || return 0
  _nc=0; [ "$_why" = game ] && _nc=1
  pause_on "$_nc"; _pr=$?
  # charging too slowly to check a switch now: looked at again at the next tick
  [ "$_pr" = 3 ] && return 0
  if [ "$_pr" = 0 ]; then
    PWHY=$_why
    case "$_why" in
      temp) [ "$PLOGGED" != temp ] && klog battery "Charging paused" "$(fmt "$_t"), back at $(fmt $((PT - 20))): $(how_txt) ($(short "$PNODE"))" ;;
      level) [ "$PLOGGED" != level ] && klog battery "Charging paused" "battery at ${_l}%, held at ${PL}%: $(how_txt) ($(short "$PNODE"))" ;;
      game) NGAME=$((NGAME + 1)); klog battery "Bypass while gaming" "$GNAME open: $(how_txt) ($(short "$PNODE"))" ;;
    esac
    [ "$_why" = game ] || PLOGGED=$_why
  elif [ "$_why" = game ]; then
    # gaming needs a switch that keeps the charger on: none here, the temperature / level pause stays
    if gate; then
      [ "$GLOW" = 1 ] || klog battery "Bypass while gaming waits" "under ${NCL}% no charging switch keeps the charger on here; tried again from ${NCL}%"
      GLOW=1; return 0
    fi
    GAME=0
    klog battery "Bypass while gaming not possible" "no charging switch or current limit kept the charger on$([ "$HOW" = cut ] && echo " (Cut the charger input is chosen)")"
  else
    POK=0
    if [ "$_pr" = 1 ]; then
      klog battery "Charging pause not possible" "this kernel has no charging switch HyperCool knows"
    else
      klog battery "Charging pause not possible" "no charging switch stopped the charging$([ "$HOW" != auto ] && echo " ($HOW only)"), it stays on until the next boot"
    fi
  fi
}

# ---------------------------------------------------------------- temperature warning
WARNED=0; NWARN=0; WBACK=0
# temperatures of the last 6 min, "<epoch>:<0.1 C>" (one per tick), for the rise in the last 5 min
TH=""; RW=${HC_BRISE:-300}
th_add() {
  _tn=$(date +%s); _tk=""
  for _e in $TH; do [ $((_tn - ${_e%%:*})) -le $((RW + 60)) ] && _tk="$_tk $_e"; done
  TH="$_tk $_tn:$1"
}
# rise in 0.1 C against the oldest sample that is 4.5 min old or more (empty = not enough history yet)
th_rise() {
  _tn=$(date +%s)
  for _e in $TH; do
    [ $((_tn - ${_e%%:*})) -ge $((RW * 9 / 10)) ] && { echo $(($1 - ${_e#*:})); return 0; }
  done
  return 1
}
# what makes it hot now: the busiest app (CPU over 2 s, cpunow.sh), the GPU load and the charging power.
# Sets WC_TXT (notification) and WC_LOG (Recent activity); runs only when a warning goes out.
warn_cause() {
  WC_TXT=""; WC_LOG=""
  _wa=""; _wp=""; _wo=""; _wq=""
  if [ "$WCAUSE" = 1 ] && [ -f "$MODDIR/common/cpunow.sh" ]; then
    # R|<percent of one core>|<pid>|<uid>|<name>, busiest first
    while IFS='|' read -r _r _pc _pi _pu _pn; do
      [ "$_r" = R ] || continue
      [ -z "$_wo" ] && { _wo=${_pn%%:*}; _wq=${_pc%.*}; }
      case "$_pu" in ''|*[!0-9]*) continue ;; esac
      [ "$_pu" -ge 10000 ] || continue
      _wa=${_pn%%:*}; _wp=${_pc%.*}; break
    done <<EOF_CN
$(sh "$MODDIR/common/cpunow.sh" 2 </dev/null 2>/dev/null)
EOF_CN
    # an app under 10% of a core is not the cause: name the busiest process instead, if it is busy
    if [ -n "$_wa" ] && [ "${_wp:-0}" -ge 10 ]; then
      WC_TXT="Busiest app: $_wa (CPU ${_wp}%)"; WC_LOG="busiest app $_wa ${_wp}% CPU"
    elif [ -n "$_wo" ] && [ "${_wq:-0}" -ge 25 ]; then
      WC_TXT="Busiest: $_wo (CPU ${_wq}%)"; WC_LOG="busiest process $_wo ${_wq}% CPU"
    fi
  fi
  [ "$WCAUSE" = 1 ] || return 0
  _gb=""
  if [ -r "$HC_SYS/class/kgsl/kgsl-3d0/gpu_busy_percentage" ]; then
    _gb=$(rd "$HC_SYS/class/kgsl/kgsl-3d0/gpu_busy_percentage" | tr -dc '0-9')
  elif [ -r "$HC_SYS/kernel/ged/hal/gpu_utilization" ]; then
    _gb=$(rd "$HC_SYS/kernel/ged/hal/gpu_utilization" | awk '{print $1+0}')
  fi
  case "$_gb" in ''|*[!0-9]*) ;; *)
    [ "$_gb" -ge 30 ] && { WC_TXT="${WC_TXT:+$WC_TXT, }GPU ${_gb}%"; WC_LOG="${WC_LOG:+$WC_LOG; }GPU ${_gb}%"; } ;;
  esac
  return 0
}
# charging power in W (one decimal), empty when not charging or not readable
chg_watts() {
  [ "$(bstatus)" = Charging ] || return 1
  _cv=$(rd "$PS/battery/voltage_now"); _ci=$(rd "$PS/battery/current_now"); _ci=${_ci#-}
  case "$_cv$_ci" in ''|*[!0-9]*) return 1 ;; esac
  awk -v v="$_cv" -v i="$_ci" 'BEGIN { w = v * i / 1e12; if (w < 0.5 || w > 300) exit 1; printf "%.1f", w }'
}
warn_tick() {
  [ "$WARN" = 1 ] && [ -n "$_t" ] || return 0
  th_add "$_t"
  _wr=$(th_rise "$_t") || _wr=""
  _wfast=0
  # early warning: 3 C or more in 5 min, from 4 C below the limit
  [ "$WRISE" = 1 ] && [ -n "$_wr" ] && [ "$_wr" -ge 30 ] && [ "$_t" -ge $((WT - 40)) ] && _wfast=1
  # WARNED: 0 none, 1 at the limit, 2 early warning (the limit itself still warns once more)
  if { [ "$WARNED" != 1 ] && [ "$_t" -ge "$WT" ]; } || { [ "$WARNED" = 0 ] && [ "$_wfast" = 1 ]; }; then
    # the next warning only after it was 3 C below the limit (or below where an early warning went out)
    if [ "$_t" -ge "$WT" ]; then WARNED=1; WBACK=$((WT - 30)); else WARNED=2; WBACK=$((_t - 30)); fi
    NWARN=$((NWARN + 1))
    warn_cause
    _ww=""; [ "$WCAUSE" = 1 ] && plugged && _ww=$(chg_watts)
    _wup=""; [ -n "$_wr" ] && [ "$_wr" -ge 5 ] && _wup=$(awk -v r="$_wr" 'BEGIN { printf "+%.1f C in the last 5 min", r / 10 }')
    _wh="Battery at $(fmt "$_t")"; [ "$_t" -lt "$WT" ] && _wh="Battery heating up fast: $(fmt "$_t")"
    _wm="$_wh$(plugged && echo " while charging${_ww:+ ($_ww W)}")$(screen_on || echo " with the screen off")${_wup:+, $_wup}.${WC_TXT:+ $WC_TXT.} Let the phone cool down: stop gaming or charging for a while."
    # no quotes inside the text: it goes through su -c in single quotes
    _wm=$(printf '%s' "$_wm" | tr -d "'\"")
    su -lp 2000 -c "cmd notification post -S bigtext -t 'HyperCool' hc_temp '$_wm'" </dev/null >/dev/null 2>&1 ||
      cmd notification post -S bigtext -t HyperCool hc_temp "$_wm" </dev/null >/dev/null 2>&1
    klog battery "$([ "$_t" -lt "$WT" ] && echo "Battery heating up fast" || echo "Battery hot")" "$(fmt "$_t"), warning at $(fmt "$WT")${_wup:+; $_wup}$(plugged && echo "; charging${_ww:+ $_ww W}")$(screen_on || echo "; screen off")${WC_LOG:+; $WC_LOG}"
  elif [ "$WARNED" != 0 ] && [ "$_t" -le "$WBACK" ]; then
    WARNED=0
  fi
}

# ---------------------------------------------------------------- history
HLAST=0; HPLUG=x; HPAUSE=x; HN=$(grep -c . "$CSV" 2>/dev/null); HN=${HN:-0}
hist_tick() {
  [ "$HIST" = 1 ] && [ -n "$_l" ] || return 0
  _now=$(date +%s)
  _hp=0; plugged && _hp=1
  [ $((_now - HLAST)) -ge "$HSTEP" ] || [ "$_hp" != "$HPLUG" ] || [ "$PAUSED" != "$HPAUSE" ] || return 0
  _hs=0; screen_on && _hs=1
  echo "$_now,$_l,${_t:-},$_hp,$_hs,$PAUSED" >> "$CSV"
  hx_flush
  HLAST=$_now; HPLUG=$_hp; HPAUSE=$PAUSED; HN=$((HN + 1))
  # the last 48 h (cut back only now and then)
  if [ "$HN" -gt 1300 ]; then
    awk -F, -v c=$((_now - 172800)) '$1 >= c' "$CSV" | tail -n 1200 > "$CSV.$$" && mv -f "$CSV.$$" "$CSV"
    rm -f "$CSV.$$"; HN=$(grep -c . "$CSV" 2>/dev/null); HN=${HN:-0}
  fi
}

# ---------------------------------------------------------------- heat exposure (with Battery history)
# heat.days: <YYYY-MM-DD> <seconds read> <seconds at 40 C or more> <seconds at 45 C or more>, last 8 days
HDAYS=$HC_DATA/heat.days
HX_T=0; HX_C=0; HX_40=0; HX_45=0
hx_tick() {
  [ "$HIST" = 1 ] && [ -n "$_t" ] || return 0
  _xn=$(date +%s)
  if [ "$HX_T" -gt 0 ]; then
    # a gap (deep sleep) counts at most 15 min: the temperature in between is not known
    _xd=$((_xn - HX_T)); [ "$_xd" -gt 900 ] && _xd=900; [ "$_xd" -lt 0 ] && _xd=0
    HX_C=$((HX_C + _xd))
    [ "$HX_TP" -ge 400 ] && HX_40=$((HX_40 + _xd))
    [ "$HX_TP" -ge 450 ] && HX_45=$((HX_45 + _xd))
  fi
  HX_T=$_xn; HX_TP=$_t
}
hx_flush() {
  [ "$HX_C" -gt 0 ] || return 0
  _xday=$(date +%Y-%m-%d)
  { cat "$HDAYS" 2>/dev/null; } | awk -v d="$_xday" -v c="$HX_C" -v a="$HX_40" -v b="$HX_45" '
    $1 == d { c += $2; a += $3; b += $4; next } NF == 4 { l[++n] = $0 }
    END { s = (n > 7) ? n - 6 : 1; for (i = s; i <= n; i++) print l[i]; print d, c, a, b }' > "$HDAYS.$$" &&
    mv -f "$HDAYS.$$" "$HDAYS"
  rm -f "$HDAYS.$$"
  HX_C=0; HX_40=0; HX_45=0
}
# ---------------------------------------------------------------- capacity measured while charging
# a charge of 30% or more: charge counter gained / % gained -> mAh of a full battery (cap.log, last 10)
CAPLOG=$HC_DATA/cap.log
CS_P=""; CS_L=""; CS_C=""
cap_tick() {
  [ "$HIST" = 1 ] && [ -n "$_l" ] || return 0
  _cc=$(rd "$PS/battery/charge_counter"); case "$_cc" in ''|*[!0-9]*) return 0 ;; esac
  if plugged && [ "$(bstatus)" = Charging ]; then
    # both ends are taken at the first look after the level changed: the counter then sits at the
    # start of a 1% step, so the rounding of the level does not skew the result
    [ -n "$CS_P" ] || { CS_P=$_l; return 0; }
    if [ -z "$CS_L" ]; then
      [ "$_l" != "$CS_P" ] && { CS_L=$_l; CS_C=$_cc; CS_LL=$_l; CS_CC=$_cc; }
      return 0
    fi
    [ "$_l" != "$CS_LL" ] && { CS_LL=$_l; CS_CC=$_cc; }
    return 0
  fi
  # session over (unplugged, full or paused): count it once
  if [ -n "$CS_L" ] && [ -n "$CS_LL" ]; then
    _cdl=$((CS_LL - CS_L)); _cdc=$((CS_CC - CS_C))
    if [ "$_cdl" -ge 30 ] && [ "$_cdc" -gt 0 ]; then
      # gained counter * 100 / gained % = a full battery; charge_counter is uAh on most kernels, mAh on some
      _cm=$((_cdc * 100 / _cdl))
      [ "$_cm" -gt 20000 ] && _cm=$((_cm / 1000))
      if [ "$_cm" -ge 1000 ] && [ "$_cm" -le 20000 ]; then
        { tail -n 9 "$CAPLOG" 2>/dev/null; echo "$(date +%s)|$CS_L|$CS_LL|$_cm"; } > "$CAPLOG.$$" && mv -f "$CAPLOG.$$" "$CAPLOG"
        rm -f "$CAPLOG.$$"
      fi
    fi
  fi
  CS_P=""; CS_L=""; CS_C=""; CS_LL=""; CS_CC=""
}
# ---------------------------------------------------------------- low-battery mode (LBON=1)
# stage 1 at LBT1 % (20/25/30): Battery Saver; 2 at 15 %: Data Saver (Play services and protected apps
# keep data); 3 at 10 %: user apps not on screen to the rare bucket; 4 at 5 %: background processes
# closed once (am kill-all: what is cached, nothing on screen, no service that runs). Each stage is left
# 3 % above its level, or at once on the charger, and puts back what it changed.
LBS=0
lb_T() { case "$1" in 1) echo "$LBT1" ;; 2) echo 15 ;; 3) echo 10 ;; 4) echo 5 ;; esac; }
lb_use() { case "$LBST" in *"$1"*) return 0 ;; esac; return 1; }
lb_enter() {
  lb_use "$1" || return 0
  case "$1" in
    1) saver_want low 1 ;;
    2) low_ds_on ;;
    3) low_bk_on ;;
    4) am kill-all </dev/null >/dev/null 2>&1 ;;
  esac
}
lb_leave() {
  case "$1" in
    1) saver_want low 0 ;;
    2) low_ds_off ;;
    3) low_bk_off ;;
  esac
}
lb_tick() {
  [ "$LBON" = 1 ] && [ -n "$_l" ] || return 0
  _lt=0
  if ! plugged; then
    for _k in 1 2 3 4; do [ "$_l" -le "$(lb_T "$_k")" ] && _lt=$_k; done
    # hysteresis: a stage is left only 3 % above its level
    while [ "$_lt" -lt "$LBS" ] && [ "$_l" -le $(( $(lb_T "$LBS") + 3 )) ]; do _lt=$LBS; done
  fi
  [ "$_lt" = "$LBS" ] && return 0
  if [ "$_lt" -gt "$LBS" ]; then
    _k=$((LBS + 1)); _lw=""
    while [ "$_k" -le "$_lt" ]; do
      lb_use "$_k" && { lb_enter "$_k"; _lw="$_lw${_lw:+, }$(lb_name "$_k")"; }
      _k=$((_k + 1))
    done
    [ -n "$_lw" ] && klog battery "Low battery: stage $_lt" "${_l}%: $_lw"
  else
    _k=$LBS
    while [ "$_k" -gt "$_lt" ]; do lb_leave "$_k"; _k=$((_k - 1)); done
    klog battery "Low battery: $([ "$_lt" = 0 ] && echo "mode left" || echo "back to stage $_lt")" "${_l}%$(plugged && echo ", charging"): changes put back"
  fi
  LBS=$_lt
  saver_sync
}
lb_name() { case "$1" in 1) echo "Battery Saver on" ;; 2) echo "Data Saver on" ;; 3) echo "idle apps to rare" ;; 4) echo "background closed" ;; esac; }
lb_stop() { [ "$LBS" -gt 0 ] || return 0; _k=$LBS; while [ "$_k" -gt 0 ]; do lb_leave "$_k"; _k=$((_k - 1)); done; LBS=0; }
# ---------------------------------------------------------------- night saver (NSV=HHMM-HHMM)
NSW=0
ns_tick() {
  [ "$NSV" != 0 ] || return 0
  # "1" in front: 0700 and the like stay plain decimal numbers for every shell
  _nh=1$(date +%H%M); _na=1${NSV%-*}; _nb=1${NSV#*-}; _nw=0
  if [ "$_na" -le "$_nb" ]; then [ "$_nh" -ge "$_na" ] && [ "$_nh" -lt "$_nb" ] && _nw=1
  else { [ "$_nh" -ge "$_na" ] || [ "$_nh" -lt "$_nb" ]; } && _nw=1; fi
  plugged && _nw=0
  if [ "$_nw" != "$NSW" ]; then
    NSW=$_nw; saver_want night "$_nw"; saver_sync
    [ "$_nw" = 1 ] && klog battery "Night saver" "Battery Saver on until $(echo "${_nb#1}" | sed 's/^\(..\)/\1:/')"
  elif [ "$_nw" = 1 ]; then
    # you may have turned it off, or unplugged meanwhile: saver_sync respects that
    saver_sync
  fi
}

_nlast=0; _nkey=x
note() {
  _nn=$(date +%s); _k="$PAUSED$POK$WARNED$PWHY$LBS$NSW"
  [ "$_k" != "$_nkey" ] || [ $((_nn - _nlast)) -ge 600 ] || return 0
  _nkey=$_k; _nlast=$_nn
  {
    printf 'temp=%s level=%s' "${_t:-?}" "${_l:-?}"
    [ "$PAUSE" = 1 ] && printf ' pause=%s%s pauses=%s' "$([ "$PAUSED" = 1 ] && echo on || echo off)" \
      "$([ "$POK" = 0 ] && echo ",unavailable")" "$NPAUSE"
    if [ "$PAUSED" = 1 ]; then printf ' switch=%s' "$(short "$PNODE")"
    elif [ "$PAUSE" = 1 ] && [ -s "$NODEF" ]; then printf ' switch=%s' "$(short "$(cut -d'|' -f2 "$NODEF")")"; fi
    [ "$PAUSE" = 1 ] && [ "$GAME" = 1 ] && printf ' gaming=%s game_bypasses=%s' "$([ "$PAUSED" = 1 ] && [ "$PWHY" = game ] && echo on || echo off)" "$NGAME"
    [ "$WARN" = 1 ] && printf ' warnings=%s' "$NWARN"
    [ "$HIST" = 1 ] && printf ' samples=%s' "$HN"
    [ "$LBON" = 1 ] && printf ' low_stage=%s' "$LBS"
    [ "$NSV" != 0 ] && printf ' night_saver=%s' "$([ "$NSW" = 1 ] && echo on || echo off)"
    printf ' last=%s\n' "$(date '+%H:%M:%S')"
  } > "$STATE"
}

# put back what batp.save holds (a keeper that was killed, or stopped while it tried a switch)
rel_save() {
  [ -s "$SAVE" ] || { rm -f "$SAVE"; return 0; }
  while IFS='|' read -r _n _nv _pv _pk; do
    [ -n "$_n" ] && [ -e "$_n" ] || continue
    # a current limit that is not ours any more (the ROM changed it) stays as it is
    [ "$_pk" = limit ] && ! took "$_n" "$_pv" && continue
    wrn "$_n" "$_nv"
  done < "$SAVE"
  rm -f "$SAVE"
}
WHY=""
stop() {
  pause_off
  rel_save
  lb_stop; low_release >/dev/null 2>&1
  if [ "$LBON" = 1 ] || [ "$NSV" != 0 ]; then saver_want low 0; saver_want night 0; saver_sync; fi
  hx_flush
  [ -n "$WHY" ] && kstop battery "$WHY"
  [ "$(cat "$PIDF" 2>/dev/null)" = "$$" ] && rm -f "$PIDF"
  exit 0
}
trap stop TERM INT HUP

on() { grep -q "^$1=1" "$HC_DATA/config.conf" 2>/dev/null; }
# a pause left by a keeper that was killed
rel_save

while :; do
  [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] || [ ! -d "$MODDIR" ] && { WHY="module disabled or removed"; stop; }
  # a feature turned off in the settings stops at once (the rest keeps going)
  [ "$PAUSE" = 1 ] && ! on chg_pause && { PAUSE=0; POK=0; pause_off; }
  [ "$HIST" = 1 ] && ! on bat_hist && HIST=0
  [ "$WARN" = 1 ] && ! on temp_warn && WARN=0
  [ "$LBON" = 1 ] && ! on low_bat && { lb_stop; saver_want low 0; saver_sync; LBON=0; }
  [ "$NSV" != 0 ] && ! on night_saver && { saver_want night 0; saver_sync; NSV=0; NSW=0; }
  # Cooler charging set to off: its level is no longer held (the stock level comes back at the next boot)
  if [ -n "$CCL$CMN" ] && grep -q '^charge_cool=0$' "$HC_DATA/config.conf" 2>/dev/null; then
    # the mA limit goes back to stock at once (when nothing else changed it since), the level at the next boot
    if [ -n "$CMN" ] && [ -s "$HC_DATA/charge_cool.ma" ]; then
      # a pause on that node ends at the stock value
      if [ "$PAUSED" = 1 ] && [ "$PNODE" = "$CMN" ]; then PNORM=$CMO; echo "$PNODE|$PNORM|$PVAL|$PKIND" > "$SAVE"
      elif [ "$(rd "$CMN")" = "$CMT" ]; then wr "$CMN" "$CMO"; fi
      rm -f "$HC_DATA/charge_cool.ma"
    fi
    CCL=""; CMN=""
  fi
  [ "$PAUSE" = 0 ] && [ "$HIST" = 0 ] && [ "$WARN" = 0 ] && [ "$LBON" = 0 ] && [ "$NSV" = 0 ] && [ -z "$CCL$CMN" ] && { WHY="turned off in the settings"; stop; }
  [ "$POK" = 0 ] && [ "$HIST" = 0 ] && [ "$WARN" = 0 ] && [ "$LBON" = 0 ] && [ "$NSV" = 0 ] && [ -z "$CCL$CMN" ] && { WHY="charging pause not possible on this phone"; stop; }
  _t=$(temp) || _t=""
  _l=$(level) || _l=""
  pause_tick
  cc_tick
  warn_tick
  hx_tick
  hist_tick
  cap_tick
  lb_tick
  ns_tick
  note
  if [ "$PAUSED" = 1 ] && { [ "$PKIND" = limit ] || [ "$PKIND" = reg ]; }; then sleep "$LSTEP"
  elif [ "$OFFT" -gt 0 ] && [ $(( $(date +%s) - OFFT )) -lt 30 ]; then sleep "$GSTEP"
  elif [ -n "$CCL$CMN" ] && [ $(( $(date +%s) - CCF )) -lt 60 ] && plugged; then sleep "$GSTEP"
  # a game from the list is running while charging: looked at every few seconds, so the bypass starts
  # soon after the game comes to the front (only pidof and a few reads; only while plugged in)
  # shellcheck disable=SC2086
  elif [ "$GAME" = 1 ] && [ "$PAUSED" = 0 ] && plugged && [ -n "$(pidof $GL 2>/dev/null)" ]; then sleep "$GSTEP"
  elif plugged || [ "$PAUSED" = 1 ]; then sleep "$STEP"; else sleep "$ISTEP"; fi
done
