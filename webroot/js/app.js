// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Yudharn
// HyperCool WebUI: the app. Reads and writes the module through the root manager's ksu.exec
(function () {
  'use strict';

  var MODID = 'hypercool';
  var DATA = '/data/adb/hypercool';
  var CFG_VER = '7';
  var ENV = 'export PATH=/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:$PATH; ';
  var HAS_KSU = (typeof window.ksu !== 'undefined' && window.ksu && typeof window.ksu.exec === 'function');

  /* constants */
  var DOZE_AGGRESSIVE = HC.DOZE_AGGRESSIVE;
  var SAVER_DEFAULT = HC.SAVER_DEFAULT;

  // grouped by what you want to do; "keys" sets the order inside a group (a feature not listed keeps its own group)
  var SECTIONS = HC.SECTIONS;

  /*
   * type: toggle | value (presets + custom number) | level (fixed choices)
   * fields: extra numeric inputs shown while the feature is on
   * text: textarea; showWhen = value of the feature that reveals it
   * apps: textarea gets an app picker
   * only: extra tag for features that exist on one brand only
   */
  var F = HC.F;

  var CHANGES = HC.CHANGES;

  var TEXT_DEFAULTS = {
    wl_list: 'wlan_pno_wl;wlan_extscan_wl;wcnss_filter_lock',
    protect_pkgs: 'com.whatsapp,com.whatsapp.w4b,org.telegram.messenger,org.telegram.plus,com.facebook.orca,jp.naver.line.android,com.discord,com.google.android.gm',
    bg_block_pkgs: '',
    bg_data_pkgs: '',
    app_disable_pkgs: '',
    x_cache_keep_pkgs: '',
    game_mode_pkgs: '',
    chg_pause_game_pkgs: '',
    rr_app_pkgs: '',
    doze_custom: DOZE_AGGRESSIVE,
    saver_constants: SAVER_DEFAULT
  };

  var PRESETS = HC.PRESETS;

  var SUBKEYS = [];
  F.forEach(function (f) {
    (f.fields || []).forEach(function (x) { SUBKEYS.push(x.k); });
    if (f.text) SUBKEYS.push(f.text.k);
  });

  // Config keys that common/apply_now.sh can put in place without a reboot. Everything else
  // (boot props, kernel one-shot tunables, the x_* extras) still needs the restart.
  var LIVE_KEYS = {};
  ('cpu_cap cpu_cap_lock cpu_cap_little cpu_cap_little_lock gpu_cap gpu_cap_lock ' +
    'refresh_rate rr_adapt rr_active rr_idle rr_hold rr_app rr_app_hz rr_app_pkgs ' +
    'heat_guard heat_guard_temp heat_guard_cpu heat_guard_rr heat_guard_bg heat_guard_dex heat_guard_saver ' +
    'charge_cool charge_cool_level charge_cool_temp ' +
    'chg_pause chg_pause_temp chg_pause_level chg_pause_how chg_pause_game chg_pause_game_screen chg_pause_game_pkgs ' +
    'temp_warn temp_warn_temp temp_warn_cause temp_warn_rise bat_hist ' +
    'low_bat low_bat_level low_bat_s1 low_bat_s2 low_bat_s3 low_bat_s4 night_saver night_saver_from night_saver_to ' +
    'game_mode game_mode_fps game_mode_scale game_mode_pkgs screen_res anim_scale ' +
    'saver_policy saver_vib saver_constants saver_trigger saver_dim smart_px ' +
    'x_cache_auto x_cache_days x_cache_min x_cache_keep x_cache_keep_pkgs x_cache_notify ' +
    'wifi_keep soff_radio soff_radio_min soff_radio_bt soff_data soff_data_min soff_data_mobile soff_data_nfc ' +
    'soff_sensors soff_sensors_min drain_alert drain_alert_notify drain_alert_rate drain_cause drain_cause_min ' +
    'wl_hunt wl_hunt_min alarm_hunt alarm_hunt_rate hibernate hibernate_min hibernate_mode ' +
    'f2fs_gc f2fs_gc_gb f2fs_gc_trim f2fs_gc_temp f2fs_gc_notify x_compact x_dexopt_auto x_dexopt_mode x_dexopt_notify ' +
    'x_dexopt_new x_dexopt_new_mode ' +
    'nr_off nr_off_soff nr_off_min nr_off_heat protect_apps protect_pkgs bg_block bg_block_pkgs bg_block_exact ' +
    'bg_data bg_data_pkgs app_bucket app_disable app_disable_pkgs app_hib app_freezer doze_aggr doze_custom ' +
    'devcfg_lock gms_doze scan_off loc_throttle net_save standby alarm_quota drain_monitor fastpair_off ble_soff ' +
    'dozewl_clean stats_reduce tracking_off debloat joyose_off').split(' ').forEach(function (k) { LIVE_KEYS[k] = 1; });

  /* state */
  var cfg = {}, saved = {}, last = {}, status = {}, freqNow = {};
  var customMode = {};
  var loadingCfg = true;

  /* command runner */
  var cbSeq = 0;
  function exec(cmd) {
    return new Promise(function (resolve) {
      if (!HAS_KSU) { resolve({ errno: 1, stdout: '', stderr: 'no ksu' }); return; }
      var name = 'hc_cb_' + Date.now() + '_' + (cbSeq++);
      window[name] = function (errno, stdout, stderr) {
        try { delete window[name]; } catch (e) { window[name] = undefined; }
        resolve({ errno: errno, stdout: stdout || '', stderr: stderr || '' });
      };
      try {
        window.ksu.exec(ENV + cmd, '{}', name);
      } catch (err) {
        try { delete window[name]; } catch (e) { window[name] = undefined; }
        resolve({ errno: 1, stdout: '', stderr: String(err) });
      }
    });
  }

  // Slow commands (dumpsys) run in the background and write to a file; the page reads the file back with
  // quick calls. The root manager's exec can hold the whole page still until its command ends, so a
  // 10 s dumpsys would freeze every tap for 10 s. Same result shape as exec().
  var bgRuns = {};
  function execBg(name, cmd) {
    if (!HAS_KSU) return exec(cmd);
    if (bgRuns[name]) return bgRuns[name];
    var f = DATA + '/ui_' + name, tag = 'HC_BG_' + name.toUpperCase() + '_EOF';
    var run = 'sh "$0" > "${0%.sh}.tmp" 2>/dev/null; mv -f "${0%.sh}.tmp" "${0%.sh}.out"';
    var start = 'mkdir -p ' + DATA + '; rm -f ' + f + '.out ' + f + '.tmp; cat > ' + f + '.sh <<\'' + tag + '\'\n' + cmd + '\n' + tag + '\n' +
      'if command -v setsid >/dev/null 2>&1; then setsid nohup sh -c \'' + run + '\' ' + f + '.sh >/dev/null 2>&1 </dev/null & ' +
      'else nohup sh -c \'' + run + '\' ' + f + '.sh >/dev/null 2>&1 </dev/null & fi; true';
    var p = exec(start).then(function () {
      return new Promise(function (resolve) {
        var waited = 0, gap = 800;
        (function poll() {
          setTimeout(function () {
            waited += gap; gap = Math.min(gap + 400, 3000);
            exec('[ -f ' + f + '.out ] && { cat ' + f + '.out; echo @@BGDONE; }').then(function (r) {
              var o = String(r.stdout || ''), i = o.lastIndexOf('@@BGDONE');
              if (i >= 0) { resolve({ errno: 0, stdout: o.slice(0, i), stderr: '' }); return; }
              if (waited > 60000) { resolve({ errno: 1, stdout: '', stderr: 'The reading took too long.' }); return; }
              poll();
            });
          }, gap);
        })();
      });
    }).then(function (r) { delete bgRuns[name]; return r; });
    bgRuns[name] = p;
    return p;
  }

  /* helpers */
  function $(id) { return document.getElementById(id); }
  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }
  function parseKV(txt) {
    var o = {};
    String(txt || '').split('\n').forEach(function (l) {
      l = l.replace(/\r$/, '');
      if (!l || l.charAt(0) === '#') return;
      var i = l.indexOf('=');
      if (i < 1) return;
      o[l.slice(0, i).trim()] = l.slice(i + 1).trim();
    });
    return o;
  }
  function sections(out) {
    var res = {}, cur = null;
    String(out).split('\n').forEach(function (l) {
      var m = /^@@([A-Z]+)$/.exec(l.trim());
      if (m) { cur = m[1]; res[cur] = []; return; }
      if (cur) res[cur].push(l);
    });
    Object.keys(res).forEach(function (k) { res[k] = res[k].join('\n'); });
    return res;
  }
  function defaults() {
    var o = {};
    F.forEach(function (f) {
      o[f.k] = f.def;
      (f.fields || []).forEach(function (x) { o[x.k] = x.def; });
      if (f.text) o[f.text.k] = TEXT_DEFAULTS[f.text.k];
    });
    return o;
  }
  function copy(o) { return JSON.parse(JSON.stringify(o)); }
  function clampNum(v, min, max, allowZero) {
    var n = parseInt(String(v).replace(/[^0-9]/g, ''), 10);
    if (isNaN(n)) return null;
    if (n === 0 && allowZero) return 0;
    return Math.max(min, Math.min(max, n));
  }
  function toggleX(btn) {
    var panel = document.getElementById(btn.getAttribute('aria-controls'));
    if (!panel) return;
    var open = btn.getAttribute('aria-expanded') === 'true';
    btn.setAttribute('aria-expanded', open ? 'false' : 'true');
    btn.setAttribute('aria-label', open ? 'Show details' : 'Hide details');
    panel.hidden = open;
  }
  var snackT;
  function snack(msg, sticky) {
    var s = $('snack');
    var bad = !!sticky || /^(Couldn't|Could not|Can't|Failed|Save failed|Backup failed|Report failed|Clean finished|Revert finished|Calibration stopped|Nothing|No |Choose apps first|Plug in|This file)/.test(String(msg));
    s.innerHTML = '';
    var t = document.createElement('span');
    t.textContent = msg;
    s.appendChild(t);
    s.classList.toggle('err', bad);
    if (bad) {
      var b = document.createElement('button');
      b.className = 'sclose';
      b.textContent = 'Dismiss';
      b.setAttribute('aria-label', 'Dismiss message');
      b.onclick = function () { clearTimeout(snackT); s.classList.remove('show', 'err'); };
      s.appendChild(b);
    }
    s.classList.add('show');
    clearTimeout(snackT);
    if (!bad) snackT = setTimeout(function () { s.classList.remove('show'); }, 2600);
  }
  function modal(title, bodyHtml, actions) {
    $('m-title').textContent = title;
    $('m-body').innerHTML = bodyHtml;
    var a = $('m-acts');
    a.innerHTML = '';
    actions.forEach(function (x) {
      var b = document.createElement('button');
      b.className = 'btn ' + (x.danger ? 'danger' : x.primary ? 'fill' : 'tonal');
      b.textContent = x.label;
      b.onclick = function () { closeModal(); if (x.fn) x.fn(); };
      a.appendChild(b);
    });
    $('modal').classList.add('show');
  }
  function closeModal() { $('modal').classList.remove('show'); }
  $('modal').addEventListener('click', function (e) { if (e.target.id === 'modal') closeModal(); });

  function beforeLeave(e) {
    if (!isDirty()) return;
    e.preventDefault();
    e.returnValue = '';
  }
  var leaveGuard = false;
  function showDiscard() {
    try { if (!(history.state && history.state.hc === 'guard')) history.pushState({ hc: 'guard' }, ''); } catch (e) {}
    modal('Discard changes?', 'Your edits are not saved yet.', [
      { label: 'Keep editing', primary: true },
      { label: 'Discard', fn: function () {
        dropCal();
        cfg = copy(saved);
        leaveGuard = false;
        syncInputs();
        updateDirty();
      } }
    ]);
  }
  document.addEventListener('keydown', function (e) {
    var open = [].slice.call(document.querySelectorAll('.modal.show'));
    if (!open.length) return;
    var el = open[open.length - 1];
    if (e.key === 'Escape') {
      e.preventDefault();
      el.classList.remove('show');
      return;
    }
    if (e.key !== 'Tab') return;
    var nodes = [].filter.call(el.querySelectorAll('button,input,select,textarea,a[href],[tabindex]:not([tabindex="-1"])'), function (n) {
      return !n.disabled && n.getClientRects().length;
    });
    if (!nodes.length) return;
    var first = nodes[0], last = nodes[nodes.length - 1];
    if (!el.contains(document.activeElement)) { e.preventDefault(); (e.shiftKey ? last : first).focus(); return; }
    if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
    else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
  });

  /* render */
  var RISK = { safe: ['Safe', ''], moderate: ['Moderate', 't-mod'], exp: ['Experimental', 't-exp'] };
  var STATE_LBL = { applied: 'Applied', partial: 'Partial', skipped: 'Unsupported', failed: 'Failed', off: 'Off' };

  function relKeys(f) {
    var ks = [f.k];
    (f.fields || []).forEach(function (x) { ks.push(x.k); });
    if (f.text) ks.push(f.text.k);
    return ks;
  }
  function statusChip(f) {
    var h = '';
    var st = status[f.k];
    var ref = Object.keys(last).length ? last : saved;
    var diffs = relKeys(f).filter(function (k) { return ref[k] !== undefined && String(ref[k]) !== String(cfg[k]); });
    var pend = diffs.length > 0;
    if (pend) h += '<span class="st pending"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M20 12a8 8 0 1 1-2.3-5.6"/><path d="M20 4v4.5h-4.5"/></svg>' +
      (diffs.every(function (k) { return LIVE_KEYS[k]; }) ? 'Ready to apply' : 'Applies after restart') + '</span>';
    // only results that need attention get a tag: partial, unsupported (skipped) and failed
    else if (st && /^(partial|skipped|failed)$/.test(st.state)) h += '<span class="st ' + esc(st.state) + '" title="Result of the last boot">' + esc(STATE_LBL[st.state] || st.state) + '</span>';
    return h;
  }
  function isPreset(f, v) { return (f.o || []).some(function (o) { return o[0] === String(v); }); }

  /* icons */
  var ICONS = HC.ICONS;
  function icon(n) {
    return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">' +
      (ICONS[n] || ICONS.dot) + '</svg>';
  }
  var F_ICON = {
    cpu_cap: 'cpu', prime_park: 'park', gpu_cap: 'gpu', gpu_idle: 'power', walt_tune: 'gauge', input_boost_off: 'touch',
    bg_cpuset: 'layers', blur_off: 'blur', charge_cool: 'bolt', cpu_idle: 'moon', wifi_keep: 'signal', soff_radio: 'bed', soff_sensors: 'moon', soff_data: 'dataoff', nr_off: 'signal', wl_hunt: 'lock', alarm_hunt: 'clock', drain_alert: 'bell', hibernate: 'moon', bat_hist: 'chart', temp_warn: 'bell', game_mode: 'game', chg_pause: 'power', bus_cap: 'mem', screen_res: 'monitor', f2fs_gc: 'disk', x_dexopt_auto: 'disk', x_dexopt_new: 'disk', ufs_pm: 'disk',
    vm_tune: 'mem', io_tune: 'pulse', debug_off: 'bug', debug_props: 'term', wakelock_block: 'lock', protect_apps: 'shield',
    app_bucket: 'apps', bg_block: 'ban', bg_data: 'dataoff', app_disable: 'warn', app_freezer: 'snow', doze_aggr: 'bed', devcfg_lock: 'sync', gms_doze: 'gms', scan_off: 'wifioff', loc_throttle: 'pulse',
    net_save: 'signal', standby: 'hour', drain_monitor: 'chart', alarm_quota: 'clock', dozewl_clean: 'apps', fastpair_off: 'signal', ble_soff: 'signal', app_hib: 'moon', low_bat: 'saver', night_saver: 'moon', stats_reduce: 'chart', tracking_off: 'eyeoff', debloat: 'trash', joyose_off: 'game', heat_guard: 'warn',
    log_reduce: 'log', saver_policy: 'saver', saver_trigger: 'percent', refresh_rate: 'monitor', rr_adapt: 'monitor', rr_app: 'monitor', saver_dim: 'leaf', smart_px: 'layers', anim_scale: 'film', apply_delay: 'clock',
    x_sched: 'gauge', x_kquiet: 'bug', x_net: 'signal', x_io: 'disk', x_xiaomi_fw: 'game', x_balanced: 'sliders', x_kcommon: 'signal', x_ram_opt: 'mem',
    x_multitask: 'layers', x_zram: 'mem', x_gms_freeze: 'gms', x_track: 'eyeoff', x_log_nuke: 'log', x_diag: 'term',
    x_props: 'sliders', x_preload: 'apps', x_cache_auto: 'trash', x_cache_keep: 'shield', cpu_cap_little: 'cpu', x_cache_notify: 'bell', boot_notify: 'bell', x_kpower: 'leaf', x_vm_lite: 'mem', x_eas: 'leaf', x_job_limit: 'clock', x_compact: 'layers', x_rpm: 'power'
  };
  // each feature goes to the group that lists it, in that order
  var SEC_POS = {};
  SECTIONS.forEach(function (sec) { (sec.keys || []).forEach(function (k, i) { SEC_POS[k] = i; }); });
  F.forEach(function (f, i) {
    SECTIONS.forEach(function (sec) { if ((sec.keys || []).indexOf(f.k) >= 0) f.s = sec.id; });
    f.pos = SEC_POS[f.k] !== undefined ? SEC_POS[f.k] : 100 + i;
  });
  var PAGE_INTRO = {
    kernel: 'Heat, CPU / GPU limits and deep sleep. Applied at boot; new values work after a restart.',
    system: 'Screen off, apps, Battery Saver and screen. Start at the top: the first groups save the most.'
  };
  var PAGE_OF = { heat: 'kernel', cpu: 'kernel', kdrain: 'kernel', soff: 'system', protect: 'system', rdrain: 'system', saver: 'system',
    screen: 'system', bcheck: 'system', priv: 'system', adv: 'system',
    xk: 'more', xram: 'more', xgoogle: 'more', xlog: 'more', xstore: 'more', xpower: 'more' };

  function swHtml(id, label) {
    return '<label class="sw"><input type="checkbox" id="' + id + '" aria-label="' + esc(label || '') + '"><span class="track"><span class="thumb">' +
      '<svg class="on" viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>' +
      '<svg class="off" viewBox="0 0 24 24"><path d="M7 7l10 10M17 7L7 17"/></svg></span></span></label>';
  }
  // "New" tag: features new in this version, until their details are opened once (per device, in this
  // WebUI's storage; a new version brings its own list)
  var NEW_VER = '2.5.0';
  var NEW_KEYS = ['wl_hunt', 'alarm_hunt', 'low_bat', 'night_saver', 'app_hib', 'drain_monitor', 'alarm_quota',
    'dozewl_clean', 'fastpair_off', 'ble_soff', 'heat_guard', 'chg_pause', 'ap_lang', 'soff_sensors', 'x_job_limit', 'x_kquiet', 'x_preload', 'bg_data', 'charge_cool', 'x_dexopt_new'];
  // features changed again later carry their own version (the tag comes back once)
  var NEW_VER_OF = { chg_pause: '2.5.2', ap_lang: '2.5.5', soff_sensors: '2.5.6', x_job_limit: '2.5.6', x_kquiet: '2.5.6', x_preload: '2.5.8', bg_data: '2.5.8', charge_cool: '2.5.9', x_dexopt_new: '2.6.1' };
  var NEW_LANGS = ['ar'];
  function newVer(k) { return NEW_VER_OF[k] || NEW_VER; }
  var newSeen = {};
  try { (JSON.parse(localStorage.getItem('hc_new_seen') || '[]') || []).forEach(function (x) { newSeen[x] = 1; }); } catch (e) { newSeen = {}; }
  function isNew(k) { return NEW_KEYS.indexOf(k) >= 0 && !newSeen[newVer(k) + ':' + k]; }
  function seenNew(k) {
    if (!isNew(k)) return;
    newSeen[newVer(k) + ':' + k] = 1;
    var t = $('new-' + k); if (t) t.remove();
    try { localStorage.setItem('hc_new_seen', JSON.stringify(Object.keys(newSeen).filter(function (x) { var i = x.indexOf(':'); return NEW_KEYS.indexOf(x.slice(i + 1)) >= 0 && x.slice(0, i) === newVer(x.slice(i + 1)); }))); } catch (e) { /* no storage: it shows again next time */ }
  }
  function openMore(k) {
    var f = F.filter(function (x) { return x.k === k; })[0];
    if (f && f.hideDetail) return;
    var m = $('more-' + k);
    if (!m) return;
    m.hidden = false;
    seenNew(k);
    var it = $('it-' + k);
    it.classList.add('open');
    it.querySelectorAll('[data-exp]').forEach(function (x) { x.setAttribute('aria-expanded', 'true'); });
  }

  // one feature card (used by the normal sections and by the red Experimental section)
  function itemHtml(f) {
    var html = '';
        var r = RISK[f.risk];
        html += '<div class="item" id="it-' + f.k + '"><div class="row">' +
          '<div class="ic">' + icon(F_ICON[f.k]) + '</div>' +
          '<div class="txt"' + (f.hideDetail ? '' : ' data-exp="' + f.k + '" role="button" tabindex="0" aria-expanded="false" aria-controls="more-' + f.k + '"') + '>' +
            '<div class="ttl">' + esc(f.t) + '</div>' +
            '<div class="desc">' + esc(f.d) + '</div>' +
            '<div class="meta">' +
            (isNew(f.k) ? '<span class="tag t-new" id="new-' + f.k + '">New</span>' : '') +
            (f.risk === 'exp' ? '<span class="tag ' + r[1] + '">' + r[0] + '</span>' : '') +
            '<span id="chip-' + f.k + '" style="display:contents"></span></div>' +
          '</div>';
        if (f.type === 'toggle') {
          html += '<div class="ctl">' + (f.hideDetail ? '' : '<button class="chev" data-exp="' + f.k + '" aria-label="Details for ' + esc(f.t) + '" aria-expanded="false" aria-controls="more-' + f.k + '">' + icon('chev') + '</button>') +
            swHtml('in-' + f.k, f.t) + '</div></div>';
        } else {
          // choices get their own full-width line under the text
          var opts = f.o.slice();
          if (f.type === 'value') opts.push(['custom', 'Custom…']);
          html += (f.hideDetail ? '' : '<button class="chev" data-exp="' + f.k + '" aria-label="Details for ' + esc(f.t) + '" aria-expanded="false" aria-controls="more-' + f.k + '">' + icon('chev') + '</button>') +
            '</div><div class="selrow"><div class="pill wide"><select id="in-' + f.k + '" aria-label="' + esc(f.t) + '">' + opts.map(function (o) {
            return '<option value="' + esc(o[0]) + '">' + esc(o[1]) + '</option>';
          }).join('') + '</select></div></div>';
        }
        // switches marked inline are shown on the card itself, not only in the details
        (f.fields || []).forEach(function (x) {
          if (x.bool && x.inline) html += '<div class="sub-row inl sub-' + f.k + '"><label>' + esc(x.label) + '</label>' + swHtml('in-' + x.k, x.label) + '</div>';
        });
        html += '<div class="more" id="more-' + f.k + '" hidden>' +
          '<div class="src">' + (f.src === 'kernel' ? 'Kernel' : 'System') + (f.only ? ', ' + esc(f.only) + ' only' : '') + '</div>' +
          (r ? '<div class="riskline">Risk: ' + r[0] + '</div>' : '') +
          (f.x ? '<div class="xdesc">' + esc(f.x) + '</div>' : '') +
          '<div class="stdet" id="det-' + f.k + '"></div>';
        if (f.type === 'value') {
          html += '<div class="sub-row" id="cv-' + f.k + '"><label>Custom value (' + f.min + '–' + f.max + ' ' + esc(f.unit) +
            (f.noOff ? '' : ', 0 = off') + ')</label><div class="num"><input type="number" inputmode="numeric" id="cn-' + f.k +
            '" min="0" max="' + f.max + '" aria-label="Custom value for ' + esc(f.t) + '"><span>' + esc(f.unit) + '</span></div></div>';
        }
        if (f.k === 'charge_cool') {
          html += '<div class="sub-row"><label class="hint" style="margin:0" id="cal-info">Not calibrated yet</label>' +
            '<button class="linkbtn" id="cal-btn">Calibrate levels</button></div>';
        }
        (f.fields || []).forEach(function (x) {
          if (x.bool && x.inline) return;
          if (x.bool) {
            html += '<div class="sub-row sub-' + f.k + '"><label>' + esc(x.label) + '</label>' + swHtml('in-' + x.k, x.label) + '</div>';
            return;
          }
          if (x.levelsel) {
            html += '<div class="sub-row sub-' + f.k + '"><label>' + esc(x.label) + '</label>' +
              '<div class="pill"><select id="in-' + x.k + '" aria-label="' + esc(x.label) + '"></select></div></div>';
            return;
          }
          if (x.sel) {
            html += '<div class="sub-row sub-' + f.k + '"><label>' + esc(x.label) + '</label>' +
              '<div class="pill"><select id="in-' + x.k + '" aria-label="' + esc(x.label) + '">' + x.sel.map(function (o) {
                return '<option value="' + esc(o[0]) + '">' + esc(o[1]) + '</option>';
              }).join('') + '</select></div></div>';
            return;
          }
          html += '<div class="sub-row sub-' + f.k + '"><label>' + esc(x.label) + ' (' + x.min + '–' + x.max +
            (x.zero ? ', ' + (x.zeroTxt || '0 = keep stock') : '') + ', default ' + x.def + ')</label>' +
            '<div class="num"><input type="number" inputmode="numeric" id="in-' + x.k + '" min="0" max="' + x.max +
            '" aria-label="' + esc(x.label) + '"><span>' + esc(x.unit) + '</span></div></div>';
        });
        if (f.text) {
          html += '<div id="tw-' + f.text.k + '"><textarea id="in-' + f.text.k + '" spellcheck="false" autocapitalize="off" aria-label="' + esc(f.text.label) + '"></textarea>' +
            '<div class="sub-row" style="margin-top:6px"><label class="hint" style="margin:0">' + esc(f.text.label) + '</label>' +
            (f.text.apps ? '<button class="linkbtn" id="pick-' + f.text.k + '">Choose apps</button>' : '') +
            (f.text.def ? '<button class="linkbtn" id="rst-' + f.text.k + '">Reset list</button>' : '') +
            '</div></div>';
        }
        // the exact nodes and settings: folded away, for those who want them
        html += '<details class="xdet"><summary class="xh">What it changes (technical)</summary><ul class="xlist" data-noi18n>' +
          String(CHANGES[f.k] || '').split('|').map(function (l) { return '<li>' + esc(l) + '</li>'; }).join('') +
          '</ul></details></div></div>';
    return html;
  }

  function render() {
    $('sec-kernel').innerHTML = '';
    $('sec-system').innerHTML = '';
    $('sec-more').innerHTML = '';
    Object.keys(PAGE_INTRO).forEach(function (pg) {
      var p = document.createElement('p'); p.className = 'ssub pintro'; p.textContent = PAGE_INTRO[pg];
      $('sec-' + pg).appendChild(p);
    });
    // a row of group names at the top of each page: tap one to jump there
    ['kernel', 'system', 'more'].forEach(function (pg) {
      var j = document.createElement('div'); j.className = 'jump'; j.setAttribute('role', 'navigation'); j.setAttribute('aria-label', 'Groups');
      SECTIONS.forEach(function (sec) {
        if (PAGE_OF[sec.id] !== pg || !F.some(function (f) { return f.s === sec.id && f.risk !== 'exp'; })) return;
        var b = document.createElement('button'); b.type = 'button'; b.textContent = sec.title;
        b.onclick = function () { var g = $('grp-' + sec.id); if (g) g.scrollIntoView({ behavior: 'smooth', block: 'start' }); };
        j.appendChild(b);
      });
      $('sec-' + pg).appendChild(j);
    });
    SECTIONS.forEach(function (sec) {
      var items = F.filter(function (f) { return f.s === sec.id && f.risk !== 'exp'; }).sort(function (a, b) { return a.pos - b.pos; });
      if (!items.length) return;
      var wrap = document.createElement('section');
      wrap.id = 'grp-' + sec.id; wrap.className = 'grp';
      var html = '<h2 class="sh">' + esc(sec.title) + '</h2><p class="ssub">' + esc(sec.sub) + '</p><div class="group home-actions feature-list">';
      items.forEach(function (f) { html += itemHtml(f); });
      html += '</div>';
      wrap.innerHTML = html;
      $('sec-' + PAGE_OF[sec.id]).appendChild(wrap);
    });
    // experimental features share one red group at the bottom of each page
    ['kernel', 'system', 'more'].forEach(function (pg) {
      var ex = F.filter(function (f) { return f.risk === 'exp' && PAGE_OF[f.s] === pg; });
      if (!ex.length) return;
      var wrap = document.createElement('section');
      wrap.innerHTML = '<h2 class="sh dz">Experimental</h2><p class="ssub dz">Can affect stability or how the phone behaves. Read the description before turning one on.</p>' +
        '<div class="group dzg home-actions feature-list">' + ex.map(itemHtml).join('') + '</div>';
      $('sec-' + pg).appendChild(wrap);
    });
    bind();
    syncInputs();
  }

  function bind() {
    F.forEach(function (f) {
      var el = $('in-' + f.k);
      if (f.type === 'toggle') {
        el.addEventListener('change', function () { cfg[f.k] = el.checked ? '1' : '0'; changed(f); });
      } else {
        el.addEventListener('change', function () {
          customMode[f.k] = (el.value === 'custom');
          if (el.value === 'custom') openMore(f.k);
          if (el.value === 'custom') {
            var cn = $('cn-' + f.k);
            if (!cn.value) cn.value = isPreset(f, cfg[f.k]) && cfg[f.k] !== '0' ? cfg[f.k] : String(f.min);
            var n = clampNum(cn.value, f.min, f.max, !f.noOff);
            cfg[f.k] = String(n === null ? f.def : n);
            setTimeout(function () { cn.focus(); }, 50);
          } else {
            cfg[f.k] = el.value;
          }
          changed(f);
        });
      }
      if (f.type === 'value') {
        var cn = $('cn-' + f.k);
        cn.addEventListener('change', function () {
          var n = clampNum(cn.value, f.min, f.max, !f.noOff);
          if (n === null) n = parseInt(f.def, 10);
          cn.value = String(n);
          cfg[f.k] = String(n);
          changed(f);
        });
      }
      (f.fields || []).forEach(function (x) {
        var inp = $('in-' + x.k);
        if (x.bool) {
          inp.addEventListener('change', function () { cfg[x.k] = inp.checked ? '1' : '0'; changed(f); });
          return;
        }
        if (x.levelsel) {
          inp.addEventListener('change', function () { cfg[x.k] = inp.value; changed(f); });
          return;
        }
        if (x.sel) {
          inp.addEventListener('change', function () { cfg[x.k] = inp.value; changed(f); });
          return;
        }
        inp.addEventListener('change', function () {
          var n = clampNum(inp.value, x.min, x.max, !!x.zero);
          if (n === null) n = parseInt(x.def, 10);
          inp.value = String(n);
          cfg[x.k] = String(n);
          changed(f);
        });
      });
      if (f.text) {
        var ta = $('in-' + f.text.k);
        ta.addEventListener('input', function () {
          cfg[f.text.k] = ta.value.replace(/\s+/g, '').replace(f.text.filter, '');
          changed(f);
        });
        ta.addEventListener('blur', function () { ta.value = cfg[f.text.k] || ''; });
        if (f.text.apps) $('pick-' + f.text.k).onclick = function () { openPicker(f); };
        if (f.text.def) $('rst-' + f.text.k).onclick = function () {
          cfg[f.text.k] = f.text.def; ta.value = f.text.def; changed(f); snack('Default values restored');
        };
      }
    });
  }

  function changed(f) {
    if (f.text && f.text.showWhen && String(cfg[f.k]) === f.text.showWhen) openMore(f.k);
    refreshItem(f);
    updateDirty();
    if (f.k === 'x_cache_auto' && cacheTxt) renderCache(cacheTxt);
  }

  document.addEventListener('click', function (e) {
    var t = e.target && e.target.closest ? e.target.closest('[data-exp]') : null;
    if (!t) return;
    var k = t.getAttribute('data-exp');
    var m = $('more-' + k);
    if (!m) return;
    m.hidden = !m.hidden;
    if (!m.hidden) seenNew(k);
    var it = $('it-' + k), open = !m.hidden;
    it.classList.toggle('open', open);
    it.querySelectorAll('[data-exp]').forEach(function (x) { x.setAttribute('aria-expanded', open ? 'true' : 'false'); });
  });

  // GPU frequency list of this phone (upper half of the table, top frequency excluded)
  var gpuNow = 0;
  function fillGpu(g) {
    var f = F.filter(function (x) { return x.k === 'gpu_cap'; })[0], sel = $('in-gpu_cap');
    if (!f || !sel) return;
    var base = f.o.filter(function (o) { return +o[0] <= 4; });
    var fl = String(g.list || '').split(/\s+/).map(Number).filter(function (n) { return n > 0; });
    fl = fl.filter(function (n, i) { return fl.indexOf(n) === i; }).sort(function (a, b) { return b - a; });
    var half = Math.max(1, Math.floor(fl.length / 2)), opts = [];
    for (var i = 1; i <= half && i < fl.length; i++) opts.push([String(Math.floor(fl[i] / 1e6)), Math.floor(fl[i] / 1e6) + ' MHz']);
    if (fl.length) base = base.map(function (o) { return o[0] === '0' ? o : [o[0], o[1] + ' (' + Math.floor((fl[+o[0]] || 0) / 1e6) + ' MHz)']; });
    f.o = base.concat(opts);
    if (fl.length) f.o[0] = ['0', 'Off (max ' + Math.floor(fl[0] / 1e6) + ' MHz)'];
    sel.innerHTML = f.o.map(function (o) { return '<option value="' + esc(o[0]) + '">' + esc(o[1]) + '</option>'; }).join('');
    gpuNow = Math.floor((+g.now || 0) / 1e6);
  }
  // a saved MHz value that is not in this phone's table maps to the nearest lower entry
  function gpuNorm(v) {
    var f = F.filter(function (x) { return x.k === 'gpu_cap'; })[0];
    if (+v > 4 && !isPreset(f, v)) {
      var mhz = f.o.filter(function (o) { return +o[0] > 4; }).map(function (o) { return +o[0]; });
      var lower = mhz.filter(function (m) { return m <= +v; });
      return lower.length ? String(lower[0]) : (mhz.length ? String(mhz[mhz.length - 1]) : '1');
    }
    return +v === 4 ? '3' : v;
  }
  function gpuCapNow(st) {
    if (!st || st.state !== 'applied' || !gpuNow) return '';
    var m = /max (\d+) MHz via/.exec(st.det);
    if (!m) return '';
    return '\nNow: GPU max ' + gpuNow + ' MHz' + (gpuNow > +m[1] ? ', the ROM raised it again since boot' : ', cap still in place');
  }

  // zram algorithms this kernel offers, and what zram0 is right now
  var zramNow = '';
  function fillZram(z) {
    var f = F.filter(function (x) { return x.k === 'x_zram'; })[0], sel = $('in-x_zram_alg');
    if (!f || !sel || !z.algs) return;
    var cur = (/\[([^\]]+)\]/.exec(z.algs) || [])[1] || '';
    var list = z.algs.replace(/[\[\]]/g, '').split(/\s+/).filter(Boolean);
    var fa = f.fields.filter(function (x) { return x.k === 'x_zram_alg'; })[0];
    fa.sel = [['keep', 'Keep ROM default' + (cur ? ' (' + cur + ')' : '')]].concat(list.map(function (a) {
      return [a, a + (a === 'lz4' ? ' (least CPU)' : a === 'zstd' ? ' (best ratio, more CPU)' : '')];
    }));
    fa.def = list.indexOf('lz4') >= 0 ? 'lz4' : 'keep';
    sel.innerHTML = fa.sel.map(function (o) { return '<option value="' + esc(o[0]) + '">' + esc(o[1]) + '</option>'; }).join('');
    var mb = Math.round((+z.size || 0) / 1048576);
    zramNow = mb ? '\nNow: zram0 ' + (mb >= 1024 ? (mb / 1024).toFixed(1).replace(/\.0$/, '') + ' GB' : mb + ' MB') + ' ' + cur + (z.prio ? ', priority ' + z.prio : ', not in use') : '';
  }

  // refresh rates this panel really has (dumpsys display): Auto plus the real modes
  function rrLbl(hz) {
    return (hz >= 144 ? 'Very high' : hz >= 120 ? 'High' : hz >= 90 ? 'Medium' : hz >= 60 ? 'Low' : hz >= 30 ? 'Very low' : 'Lowest') + ' (' + hz + ' Hz)';
  }
  function fillRr(r) {
    var m = String(r.modes || '').split(/\s+/).map(Number).filter(function (n) { return n > 0; });
    m = m.filter(function (n, i) { return m.indexOf(n) === i; }).sort(function (a, b) { return a - b; });
    if (!m.length) return;
    var fr = F.filter(function (x) { return x.k === 'rr_adapt'; })[0], fc = F.filter(function (x) { return x.k === 'refresh_rate'; })[0];
    if (fr) {
      var act = m.length > 1 ? m.slice(1) : m, idl = m.length > 1 ? m.slice(0, -1) : m;
      // touch rate: 60 Hz and up (LTPO panels also list 1-48 Hz modes, only useful as idle rates)
      if (act.some(function (h) { return h >= 60; })) act = act.filter(function (h) { return h >= 60; });
      [['rr_active', act.slice().reverse(), 'Auto (panel max)'],
       ['rr_idle', idl, 'Auto (panel min)']].forEach(function (z) {
        var x = fr.fields.filter(function (y) { return y.k === z[0]; })[0], sel = $('in-' + z[0]);
        x.sel = [['0', z[2]]].concat(z[1].map(function (h) { return [String(h), rrLbl(h)]; }));
        x.def = '0';
        var nums = z[1].map(Number);
        [saved, cfg, last].forEach(function (o) { if (o[z[0]] !== undefined && String(o[z[0]]) !== '0' && nums.indexOf(+o[z[0]]) < 0) o[z[0]] = '0'; });
        if (sel) {
          sel.innerHTML = x.sel.map(function (o) { return '<option value="' + esc(o[0]) + '">' + esc(o[1]) + '</option>'; }).join('');
          sel.value = cfg[z[0]];
        }
      });
    }
    // Game battery mode: 30 / 45 / 60 FPS and the rates of this panel, up to its fastest one
    var fg = F.filter(function (x) { return x.k === 'game_mode'; })[0];
    if (fg) {
      var mx = m[m.length - 1], gc = [30, 45, 60].concat(m.filter(function (h) { return h >= 30; }))
        .filter(function (h, i, a) { return h <= mx && a.indexOf(h) === i; }).sort(function (a, b) { return a - b; });
      if (!gc.length) gc = [mx];
      var gx = fg.fields.filter(function (y) { return y.k === 'game_mode_fps'; })[0], gs = $('in-game_mode_fps');
      gx.def = gc.indexOf(60) >= 0 ? '60' : String(gc[gc.length - 1]);
      gx.sel = gc.map(function (h) { return [String(h), h + ' FPS' + (String(h) === gx.def ? ' (default)' : '')]; }).concat([['0', 'Don\u2019t change']]);
      [saved, cfg, last].forEach(function (o) {
        if (o.game_mode_fps !== undefined && String(o.game_mode_fps) !== '0' && gc.indexOf(+o.game_mode_fps) < 0) o.game_mode_fps = gx.def;
      });
      if (gs) {
        gs.innerHTML = gx.sel.map(function (o) { return '<option value="' + esc(o[0]) + '">' + esc(o[1]) + '</option>'; }).join('');
        gs.value = cfg.game_mode_fps != null ? String(cfg.game_mode_fps) : gx.def;
      }
    }
    // Lower refresh rate for chosen apps: the panel rates from 30 Hz up to one below the fastest
    var fa = F.filter(function (x) { return x.k === 'rr_app'; })[0];
    if (fa && m.length > 1) {
      var ac = m.filter(function (h) { return h >= 30 && h < m[m.length - 1]; });
      if (ac.length) {
        var ax = fa.fields[0], as = $('in-rr_app_hz');
        ax.def = ac.indexOf(60) >= 0 ? '60' : String(ac[ac.length - 1]);
        ax.sel = ac.map(function (h) { return [String(h), h + ' Hz' + (String(h) === ax.def ? ' (default)' : '')]; });
        [saved, cfg, last].forEach(function (o) { if (o.rr_app_hz !== undefined && ac.indexOf(+o.rr_app_hz) < 0) o.rr_app_hz = ax.def; });
        if (as) {
          as.innerHTML = ax.sel.map(function (o) { return '<option value="' + esc(o[0]) + '">' + esc(o[1]) + '</option>'; }).join('');
          as.value = cfg.rr_app_hz != null ? String(cfg.rr_app_hz) : ax.def;
        }
      }
    }
    if (fc) {
      fc.o = [['0', 'Don\u2019t change']].concat(m.slice().reverse().map(function (h) { return [String(h), h + ' Hz']; }));
      var cs = $('in-refresh_rate');
      if (cs) cs.innerHTML = fc.o.concat([['custom', 'Custom\u2026']]).map(function (o) { return '<option value="' + esc(o[0]) + '">' + esc(o[1]) + '</option>'; }).join('');
    }
  }

  // live check: is the cap written at boot still in place?
  function capNow(st) {
    if (!st || st.state !== 'applied' && st.state !== 'partial') return '';
    var set = {}, out = [], reset = 0;
    (st.det.match(/policy\d+=\d+MHz/g) || []).forEach(function (x) {
      var m = /(policy\d+)=(\d+)MHz/.exec(x); set[m[1]] = +m[2];
    });
    Object.keys(set).forEach(function (p) {
      var v = String(freqNow[p] || '').split('|'), now = Math.floor((+v[0] || 0) / 1000);
      if (!now) return;
      if (now > set[p]) reset++;
      out.push(p + ' ' + now + ' MHz');
    });
    if (!out.length) return '';
    return '\nNow: ' + out.join(', ') + (reset ? ', the ROM raised it again since boot' : ', cap still in place');
  }
  function refreshItem(f) {
    $('chip-' + f.k).innerHTML = statusChip(f);
    var st = status[f.k];
    $('det-' + f.k).textContent = (st ? 'Last apply: ' + (STATE_LBL[st.state] || st.state) + (st.det ? ': ' + st.det : '') : '') +
      (f.k === 'cpu_cap' ? capNow(st) : f.k === 'gpu_cap' ? gpuCapNow(st) : f.k === 'x_zram' ? zramNow : '');
    var v = String(cfg[f.k]);
    var active = f.type === 'toggle' ? v === '1' : v !== '0';
    if (f.type === 'value') {
      var custom = customMode[f.k] || !isPreset(f, v);
      $('in-' + f.k).value = custom ? 'custom' : v;
      $('cv-' + f.k).style.display = custom ? '' : 'none';
      if (custom) $('cn-' + f.k).value = v;
    }
    document.querySelectorAll('.sub-' + f.k).forEach(function (row) { row.style.display = active ? '' : 'none'; });
    (f.fields || []).forEach(function (x) {
      if (!x.when || !active) return;
      var el = $('in-' + x.k), row = el && el.closest('.sub-row');
      if (row) row.style.display = String(cfg[x.when[0]]) === x.when[1] ? '' : 'none';
    });
    if (f.text) {
      var show = f.text.showWhen ? v === f.text.showWhen : true;
      $('tw-' + f.text.k).style.display = show ? '' : 'none';
      $('in-' + f.text.k).disabled = !active;
      var pb = $('pick-' + f.text.k);
      if (pb) pb.disabled = !active;
    }
  }

  function syncInputs() {
    F.forEach(function (f) {
      var el = $('in-' + f.k);
      var v = cfg[f.k] != null ? String(cfg[f.k]) : f.def;
      if (f.type === 'toggle') {
        el.checked = (v === '1');
      } else if (f.type === 'level') {
        if (f.k === 'gpu_cap') v = gpuNorm(v);
        if (!isPreset(f, v)) v = f.def;
        el.value = v;
      } else {
        var n = clampNum(v, f.min, f.max, !f.noOff);
        v = String(n === null ? f.def : n);
      }
      cfg[f.k] = v;
      (f.fields || []).forEach(function (x) {
        var fv = cfg[x.k] != null ? String(cfg[x.k]) : x.def;
        if (x.bool) { $('in-' + x.k).checked = (fv === '1'); cfg[x.k] = fv === '1' ? '1' : '0'; return; }
        if (x.levelsel) { fillLevels(fv); cfg[x.k] = $('in-' + x.k).value; return; }
        if (x.sel) {
          if (!x.sel.some(function (o) { return o[0] === fv; })) fv = x.def;
          $('in-' + x.k).value = fv;
          cfg[x.k] = fv;
          return;
        }
        var fn = clampNum(fv, x.min, x.max, !!x.zero);
        fv = String(fn === null ? x.def : fn);
        $('in-' + x.k).value = fv;
        cfg[x.k] = fv;
      });
      if (f.text) $('in-' + f.text.k).value = cfg[f.text.k] || '';
      refreshItem(f);
    });
    updateDirty();
  }

  var abarT = 0, abarRest = false, applyingNow = false;
  // tap "N unsaved changes": the list before Save
  function reviewChanges() {
    if (!$('dirty').classList.contains('tap')) return;
    var ch = cfgDiff(saved, cfg);
    if (pendingCal) ch.push('Charger calibration: new values');
    modal(ch.length + (ch.length === 1 ? ' unsaved change' : ' unsaved changes'),
      '<ul class="chg-list">' + ch.map(function (x) {
        var i = x.indexOf(': ');
        return '<li><b>' + esc(x.slice(0, i)) + '</b><span>' + esc(x.slice(i + 2)) + '</span></li>';
      }).join('') + '</ul>', [
        { label: 'Close' },
        { label: 'Save', primary: true, fn: function () { $('save').click(); } }
      ]);
  }
  $('dirty').addEventListener('click', reviewChanges);
  $('dirty').addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); reviewChanges(); } });
  function abarShow() {
    if (!$('mstate').classList.contains('tap')) return;
    clearTimeout(abarT); abarT = 0; abarRest = false; updateDirty();
  }
  ['mstate', 'mstate-mini'].forEach(function (id) {
    var x = $(id);
    if (!x) return;
    x.addEventListener('click', abarShow);
    x.addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); abarShow(); } });
  });
  function isDirty() {
    return !!pendingCal || Object.keys(cfg).some(function (k) { return String(cfg[k]) !== String(saved[k]); });
  }
  // saved keys that differ from the boot snapshot, split into the ones Apply now can do live
  // and the ones that still need a restart
  function pendingKeys() {
    var res = { live: [], boot: [] };
    if (!Object.keys(last).length) return res;
    Object.keys(cfg).forEach(function (k) {
      if (k === 'cfg_ver' || last[k] === undefined || String(cfg[k]) === String(last[k])) return;
      (LIVE_KEYS[k] ? res.live : res.boot).push(k);
    });
    return res;
  }
  function updateDirty() {
    var dirty = isDirty();
    var pk = pendingKeys();
    var pend = pk.live.length + pk.boot.length > 0;
    // unsaved changes keep the bar; "saved, restart to apply" shows for 5 s, then the header pill holds it
    var showPend = !dirty && pend && !abarRest;
    if (!dirty && pend && !abarRest && !abarT) abarT = setTimeout(function () { abarT = 0; abarRest = true; updateDirty(); }, 5000);
    if (dirty || !pend) { clearTimeout(abarT); abarT = 0; abarRest = false; }
    $('abar').hidden = loadingCfg || !(dirty || showPend);
    var nch = dirty ? cfgDiff(saved, cfg).length + (pendingCal ? 1 : 0) : 0;
    $('dirty').textContent = dirty ? (nch ? nch + (nch === 1 ? ' unsaved change' : ' unsaved changes') : 'Unsaved changes') :
      (pk.boot.length && pk.live.length ? 'Saved, restart for some changes' :
        pk.boot.length ? 'Saved, restart to apply' : 'Saved, ready to apply');
    $('dirty').classList.toggle('tap', dirty && nch > 0);
    if (dirty && nch > 0) { $('dirty').setAttribute('role', 'button'); $('dirty').setAttribute('tabindex', '0'); }
    else { $('dirty').removeAttribute('role'); $('dirty').removeAttribute('tabindex'); }
    $('save').hidden = !dirty;
    var ab = $('apply');
    ab.hidden = !HAS_KSU || loadingCfg || !pk.live.length;
    ab.disabled = applyingNow;
    $('savereboot').textContent = dirty ? 'Save and restart' : 'Restart';
    if (dirty && !loadingCfg) {
      window.addEventListener('beforeunload', beforeLeave);
      if (!leaveGuard) {
        try {
          if (!(history.state && history.state.hc === 'guard')) history.pushState({ hc: 'guard' }, '');
          leaveGuard = true;
        } catch (e) { leaveGuard = false; }
      }
    } else if (!dirty) {
      window.removeEventListener('beforeunload', beforeLeave);
    }
    updateState();
  }

  function renderSummary(bootTime) {
    var c = { applied: 0, partial: 0, skipped: 0, failed: 0, off: 0 };
    Object.keys(status).forEach(function (k) { if (c[status[k].state] !== undefined) c[status[k].state]++; });
    var h;
    if (!Object.keys(status).length) {
      h = HAS_KSU ? '<span class="lbl">No boot report yet. Restart once after installing.</span>' : '';
    } else {
      h = '<span class="lbl">Last boot' + (bootTime ? ' (' + esc(bootTime.trim()) + ')' : '') + ':</span>' +
        '<span class="st applied">' + c.applied + ' applied</span>' +
        (c.partial ? '<span class="st partial">' + c.partial + ' partial</span>' : '') +
        (c.skipped ? '<span class="st">' + c.skipped + ' unsupported</span>' : '') +
        (c.failed ? '<span class="st failed">' + c.failed + ' failed</span>' : '') +
        '<span class="st">' + c.off + ' off</span>';
    }
    $('summary').innerHTML = h;
    updateState();
  }

  var PRESET_INFO = HC.PRESET_INFO;
  // values a preset would load (lists and custom strings are not part of a preset)
  // personal settings, not tuning: no preset changes them
  // Max battery and Cool gaming list what they switch on; these are left as the user has them when a preset does not mention them
  var PRESET_SOFT = HC.PRESET_SOFT;
  function softKept(pr, f) { return !!(pr.soft && PRESET_SOFT[f.k] && pr.v[f.k] === undefined); }
  var PRESET_KEEP = { apply_delay: 1, boot_notify: 1, x_cache_notify: 1, x_cache_keep: 1, x_cache_keep_pkgs: 1, x_cache_days: 1 };
  function presetTarget(pr) {
    var d = defaults(), t = {};
    if (pr.v === 'custom') {
      if (!CUSTOM) return { __none: '1' };
      pr = { v: CUSTOM };
    }
    F.forEach(function (f) {
      if (PRESET_KEEP[f.k] || softKept(pr, f)) return;
      var v;
      if (pr.v === null) v = d[f.k];
      else if (pr.v === 'off') v = '0';
      else if (pr.v === 'kernel') v = (f.src === 'kernel') ? d[f.k] : '0';
      else v = (pr.v[f.k] !== undefined) ? pr.v[f.k] : '0';
      t[f.k] = v;
      if (v === '0') return; // sub-values of a switched-off feature do not matter
      (f.fields || []).forEach(function (x) {
        if (PRESET_KEEP[x.k]) return;
        t[x.k] = (pr.v && typeof pr.v === 'object' && pr.v[x.k] !== undefined) ? pr.v[x.k] : d[x.k];
      });
    });
    return t;
  }
  // only the preset that matches the current options gets the check mark
  function markPresets() {
    var hit = -1;
    PRESETS.forEach(function (pr, n) {
      if (hit >= 0) return;
      var t = presetTarget(pr);
      if (Object.keys(t).every(function (k) { return String(cfg[k]) === String(t[k]); })) hit = n;
    });
    document.querySelectorAll('[data-preset]').forEach(function (el) {
      el.classList.toggle('sel', parseInt(el.getAttribute('data-preset'), 10) === hit);
    });
  }
  var presetsBound = false;
  function renderPresets() {
    var p = $('presets');
    p.innerHTML = PRESETS.map(function (pr, n) {
      var inf = PRESET_INFO[n] || { i: 'dot', d: '' }, d = inf.d, x = inf.x, extra = '', xt = '';
      if (x) xt = '<button type="button" class="xtoggle" data-pdet="1" aria-expanded="false" aria-controls="pd-' + n + '" aria-label="Show details"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M6 9.5l6 6 6-6"/></svg></button>';
      if (pr.v === 'custom') {
        d = CUSTOM ? 'Your own saved settings. Tap to load them.' : 'Set every option the way you like, then save it here as your own preset.';
        extra = '<button class="btn tonal psave" data-psave>' + (CUSTOM ? 'Save current settings again' : 'Save current settings') + '</button>';
      }
      return '<div class="item press" data-preset="' + n + '"><div class="row"><div class="ic">' + icon(inf.i) + '</div>' +
        '<div class="txt"><div class="xhead"><div class="ttl">' + esc(pr.n) + '</div>' + xt + '</div><div class="desc">' + esc(d) + '</div>' +
        (x ? '<div class="xpanel" id="pd-' + n + '" hidden>' + esc(x) + '</div>' : '') + extra + '</div>' +
        '<span class="pchk" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg></span></div></div>';
    }).join('');
    markPresets();
    if (presetsBound) return;
    presetsBound = true;
    p.addEventListener('click', function (e) {
      var det = e.target.closest ? e.target.closest('[data-pdet]') : null;
      if (det) { e.stopPropagation(); toggleX(det); return; }
      if (e.target.closest && e.target.closest('[data-psave]')) { askSaveCustom(); return; }
      var it = e.target.closest ? e.target.closest('[data-preset]') : null;
      if (it) applyPreset(PRESETS[parseInt(it.getAttribute('data-preset'), 10)]);
    });
  }
  // Custom preset: a snapshot of the switches and options (app lists and custom strings are kept out)
  var CUSTOM = null;
  var CUSTOM_SKIP = ['apply_delay', 'protect_pkgs', 'wl_list', 'bg_block_pkgs', 'bg_data_pkgs', 'app_disable_pkgs', 'x_cache_keep_pkgs', 'doze_custom', 'saver_constants'];
  function askSaveCustom() {
    modal('Custom preset', '<p>Save the current switches and options as your Custom preset? App lists are not included. You can load it later with one tap.</p>',
      [{ label: 'Cancel' }, { label: 'Save', primary: true, fn: saveCustom }]);
  }
  function saveCustom() {
    if (!HAS_KSU) return;
    var keys = [];
    F.forEach(function (f) {
      keys.push(f.k);
      (f.fields || []).forEach(function (x) { keys.push(x.k); });
    });
    var obj = {}, lines = [];
    keys.forEach(function (k) {
      if (CUSTOM_SKIP.indexOf(k) >= 0 || cfg[k] === undefined) return;
      var v = String(cfg[k]).replace(/['\n\r]/g, '');
      obj[k] = v;
      lines.push("'" + k + '=' + v + "'");
    });
    exec('mkdir -p ' + DATA + ' && printf "%s\\n" ' + lines.join(' ') + ' > ' + DATA + '/custom_preset.conf && echo OK').then(function (r) {
      if (/OK/.test(r.stdout || '')) { CUSTOM = obj; renderPresets(); snack('Custom preset saved'); }
      else snack('Couldn\'t save the Custom preset. Check free space, then try again.');
    });
  }

  function applyPreset(pr) {
    if (pr.v === 'custom') {
      if (!CUSTOM) { askSaveCustom(); return; }
      pr = { n: 'Custom', v: CUSTOM };
    }
    var d = defaults();
    if (pr.v === null) {
      Object.keys(d).forEach(function (k) {
        // keep the user's own lists
        if (k === 'protect_pkgs' || k === 'wl_list' || k === 'bg_block_pkgs' || k === 'bg_data_pkgs' || k === 'app_disable_pkgs' || k === 'x_cache_keep_pkgs' ||
            k === 'game_mode_pkgs' || k === 'chg_pause_game_pkgs' || k === 'rr_app_pkgs' || k === 'doze_custom' || k === 'saver_constants') return;
        if (PRESET_KEEP[k]) return;
        cfg[k] = d[k];
      });
    } else {
      F.forEach(function (f) {
        if (PRESET_KEEP[f.k] || softKept(pr, f)) return;
        if (pr.v === 'off') cfg[f.k] = '0';
        else if (pr.v === 'kernel') cfg[f.k] = (f.src === 'kernel') ? d[f.k] : '0';
        else cfg[f.k] = (pr.v[f.k] !== undefined) ? pr.v[f.k] : '0';
        (f.fields || []).forEach(function (x) {
          if (PRESET_KEEP[x.k]) return;
          cfg[x.k] = (typeof pr.v === 'object' && pr.v[x.k] !== undefined) ? pr.v[x.k] : d[x.k];
        });
      });
    }
    customMode = {};
    syncInputs();
    snack(pr.n + ' preset loaded, press Save');
  }

  /* app picker */
  var pk = { f: null, sel: {}, apps: [] };

  function nativeList(type) {
    try {
      if (window.ksu && typeof window.ksu.listPackages === 'function') {
        var r = JSON.parse(window.ksu.listPackages(type));
        if (Array.isArray(r)) return r;
      }
    } catch (e) { /* not supported */ }
    return null;
  }
  function nativeLabels(pkgs) {
    var map = {};
    try {
      if (window.ksu && typeof window.ksu.getPackagesInfo === 'function') {
        for (var i = 0; i < pkgs.length; i += 60) {
          var info = JSON.parse(window.ksu.getPackagesInfo(JSON.stringify(pkgs.slice(i, i + 60))));
          (info || []).forEach(function (x) { if (x && x.packageName) map[x.packageName] = x.appLabel || ''; });
        }
      }
    } catch (e) { /* not supported */ }
    return map;
  }

  function loadApps(includeSystem) {
    var user = nativeList('user');
    var p;
    if (user) {
      var all = user.slice();
      if (includeSystem) all = all.concat(nativeList('system') || []);
      p = Promise.resolve({ pkgs: all, native: true });
    } else {
      p = exec('pm list packages ' + (includeSystem ? '' : '-3') + ' 2>/dev/null | cut -d: -f2').then(function (r) {
        return { pkgs: r.stdout.split('\n').map(function (s) { return s.trim(); }).filter(Boolean), native: false };
      });
    }
    return p.then(function (res) {
      var labels = res.native ? nativeLabels(res.pkgs) : {};
      var seen = {};
      return res.pkgs.filter(function (x) { if (seen[x]) return false; seen[x] = 1; return /^[A-Za-z0-9._]+$/.test(x); })
        .map(function (x) { return { pkg: x, label: labels[x] || '', icon: res.native }; });
    });
  }

  function openPicker(f) {
    pk.f = f;
    pk.sel = {};
    (f.custom ? f.custom.get() : String(cfg[f.text.k] || '')).split(',').filter(Boolean).forEach(function (x) { pk.sel[x] = true; });
    $('pk-title').textContent = f.custom ? f.custom.title : f.text.k === 'protect_pkgs' ? 'Protected apps' : f.text.k === 'bg_block_pkgs' ? 'Block in background' : f.text.k === 'bg_data_pkgs' ? 'No mobile data in background' : f.text.k === 'x_cache_keep_pkgs' ? 'Keep cache of these apps' :
      f.text.k === 'game_mode_pkgs' ? 'Games' : f.text.k === 'chg_pause_game_pkgs' ? 'Games for bypass' : f.text.k === 'rr_app_pkgs' ? 'Apps at the lower refresh rate' : 'Disable apps (pick with care)';
    $('pk-search').value = '';
    $('pk-list').innerHTML = '<div class="hint">Reading installed apps…</div>';
    $('picker').classList.add('show');
    if (!HAS_KSU) { $('pk-list').innerHTML = '<div class="hint">App list needs the KernelSU manager.</div>'; return; }
    loadApps(f.custom ? true : !!f.text.sys).then(function (apps) {
      // keep entries from the list that are not installed, so nothing is lost silently
      Object.keys(pk.sel).forEach(function (x) {
        if (!apps.some(function (a) { return a.pkg === x; })) apps.push({ pkg: x, label: '(not installed)', icon: false });
      });
      apps.sort(function (a, b) {
        var sa = pk.sel[a.pkg] ? 0 : 1, sb = pk.sel[b.pkg] ? 0 : 1;
        if (sa !== sb) return sa - sb;
        return (a.label || a.pkg).toLowerCase() < (b.label || b.pkg).toLowerCase() ? -1 : 1;
      });
      pk.apps = apps;
      drawPicker();
    });
  }

  function drawPicker() {
    var q = $('pk-search').value.trim().toLowerCase();
    var list = pk.apps.filter(function (a) { return !q || a.pkg.toLowerCase().indexOf(q) >= 0 || a.label.toLowerCase().indexOf(q) >= 0; });
    var cnt = Object.keys(pk.sel).filter(function (k) { return pk.sel[k]; }).length;
    $('pk-count').textContent = cnt + ' selected, ' + list.length + ' shown';
    $('pk-list').innerHTML = list.slice(0, 400).map(function (a) {
      return '<label class="pk">' +
        (a.icon ? '<img loading="lazy" src="ksu://icon/' + esc(a.pkg) + '" onerror="this.style.visibility=\'hidden\'" alt="">' : '<span class="ph"></span>') +
        '<span class="nm"><b>' + esc(a.label || a.pkg) + '</b>' + (a.label ? '<small>' + esc(a.pkg) + '</small>' : '') + '</span>' +
        '<input type="checkbox" data-p="' + esc(a.pkg) + '"' + (pk.sel[a.pkg] ? ' checked' : '') + '></label>';
    }).join('') || '<div class="hint">' + (q ? 'No apps match \u201c' + esc(q) + '\u201d.' : 'No apps on this phone.') + '</div>';
  }

  $('pk-list').addEventListener('change', function (e) {
    var p = e.target && e.target.getAttribute('data-p');
    if (!p) return;
    pk.sel[p] = e.target.checked;
    var cnt = Object.keys(pk.sel).filter(function (k) { return pk.sel[k]; }).length;
    $('pk-count').textContent = cnt + ' selected';
  });
  $('pk-search').addEventListener('input', drawPicker);
  $('pk-cancel').onclick = function () { $('picker').classList.remove('show'); };
  $('pk-done').onclick = function () {
    var f = pk.f;
    var chosen = Object.keys(pk.sel).filter(function (k) { return pk.sel[k]; });
    if (f.custom) { $('picker').classList.remove('show'); f.custom.done(chosen); return; }
    cfg[f.text.k] = chosen.join(',');
    $('in-' + f.text.k).value = cfg[f.text.k];
    $('picker').classList.remove('show');
    changed(f);
  };
  $('picker').addEventListener('click', function (e) { if (e.target.id === 'picker') $('picker').classList.remove('show'); });

  /* io */
  var ORDER = [
    ['Heat control (kernel)', ['cpu_cap', 'cpu_cap_lock', 'cpu_cap_little', 'cpu_cap_little_lock', 'prime_park', 'gpu_cap', 'gpu_cap_lock', 'bus_cap', 'bus_cap_lock', 'gpu_idle', 'gpu_idle_timer', 'gpu_idle_low', 'gpu_throttle', 'walt_tune', 'walt_hispeed_load',
      'walt_up_rate', 'walt_sched_boost_off', 'walt_task_util', 'input_boost_off', 'input_boost_mode', 'bg_cpuset', 'bg_uclamp', 'bg_daemons', 'bg_sys_uclamp', 'bg_sys_latency', 'bg_rel', 'blur_off', 'heat_guard', 'heat_guard_temp', 'heat_guard_cpu', 'heat_guard_rr', 'heat_guard_bg', 'heat_guard_dex', 'heat_guard_saver', 'temp_warn', 'temp_warn_temp', 'temp_warn_cause', 'temp_warn_rise', 'game_mode', 'game_mode_fps', 'game_mode_scale', 'game_mode_pkgs', 'charge_cool', 'charge_cool_level', 'charge_cool_temp', 'chg_pause', 'chg_pause_temp', 'chg_pause_level', 'chg_pause_game', 'chg_pause_game_screen', 'chg_pause_game_pkgs', 'chg_pause_how']],
    ['Battery drain (kernel)', ['wifi_keep', 'soff_radio', 'soff_radio_min', 'soff_radio_bt', 'soff_data', 'soff_data_min', 'soff_data_mobile', 'soff_data_nfc', 'soff_sensors', 'soff_sensors_min', 'nr_off', 'nr_off_soff', 'nr_off_min', 'nr_off_heat', 'drain_alert', 'drain_alert_notify', 'drain_alert_rate', 'drain_cause', 'drain_cause_min', 'wl_hunt', 'wl_hunt_min', 'alarm_hunt', 'alarm_hunt_rate', 'bat_hist', 'cpu_idle', 'ufs_pm', 'vm_tune', 'vm_writeback', 'vm_stat_interval', 'vm_dirty_bg', 'vm_dirty', 'io_tune', 'debug_off',
      'debug_props', 'wakelock_block', 'wl_list']],
    ['Protected apps', ['protect_apps', 'protect_pkgs', 'app_bucket', 'bg_block', 'bg_block_pkgs', 'bg_block_exact', 'bg_data', 'bg_data_pkgs', 'hibernate', 'hibernate_min', 'hibernate_mode', 'app_hib', 'app_disable', 'app_disable_pkgs']],
    ['Battery drain (HyperOS / ROM)', ['app_freezer', 'doze_aggr', 'doze_custom', 'devcfg_lock', 'gms_doze', 'scan_off', 'loc_throttle', 'net_save',
      'standby', 'drain_monitor', 'alarm_quota', 'dozewl_clean', 'fastpair_off', 'ble_soff', 'stats_reduce', 'tracking_off', 'debloat', 'joyose_off', 'x_preload', 'log_reduce']],
    ['Long battery / saver', ['saver_policy', 'saver_vib', 'saver_constants', 'saver_trigger', 'low_bat', 'low_bat_level', 'low_bat_s1', 'low_bat_s2', 'low_bat_s3', 'low_bat_s4', 'night_saver', 'night_saver_from', 'night_saver_to', 'saver_dim', 'smart_px', 'refresh_rate', 'rr_adapt', 'rr_active', 'rr_idle', 'rr_hold', 'rr_app', 'rr_app_hz', 'rr_app_pkgs', 'anim_scale', 'screen_res']],
    ['Advanced', ['apply_delay', 'boot_notify']],
    ['More: extra kernel', ['x_sched', 'x_kquiet', 'x_net', 'x_net_tcp', 'x_io', 'x_xiaomi_fw', 'x_balanced', 'x_bal_bus', 'x_kcommon']],
    ['More: RAM', ['x_ram_opt', 'x_ram_level', 'x_multitask', 'x_compact', 'x_zram', 'x_zram_size', 'x_zram_custom', 'x_zram_alg']],
    ['More: Google services', ['x_gms_freeze', 'x_track']],
    ['More: logging', ['x_log_nuke', 'x_diag', 'x_props']],
    ['More: extra power saving', ['x_kpower', 'x_vm_lite', 'x_eas', 'x_eas_cstate', 'x_job_limit', 'x_job_flex', 'x_rpm']],
    ['More: storage', ['x_cache_auto', 'x_cache_days', 'x_cache_min', 'x_cache_keep', 'x_cache_keep_pkgs', 'x_cache_notify', 'f2fs_gc', 'f2fs_gc_gb', 'f2fs_gc_trim', 'f2fs_gc_temp', 'f2fs_gc_notify', 'x_dexopt_auto', 'x_dexopt_mode', 'x_dexopt_notify', 'x_dexopt_new', 'x_dexopt_new_mode']]
  ];

  function buildConfig() {
    // an older WebUI must not downgrade a config written by a newer build
    var cv = parseInt(cfg.cfg_ver, 10);
    if (!(cv >= parseInt(CFG_VER, 10))) cv = parseInt(CFG_VER, 10);
    var out = '# HyperCool configuration (written by WebUI)\n# 1 = ON, 0 = OFF. Applied ONCE at the next boot.\ncfg_ver=' + cv + '\n';
    ORDER.forEach(function (g) {
      out += '\n# ---------- ' + g[0] + ' ----------\n';
      g[1].forEach(function (k) { out += k + '=' + String(cfg[k] == null ? '' : cfg[k]).replace(/[\r\n]/g, '') + '\n'; });
    });
    return out;
  }

  // Config is written as plain quoted lines (no base64: toybox base64 -d on
  // HyperOS could return an empty file silently). Values never contain a single
  // quote because every field is filtered, and quotes are stripped here anyway.
  // charger calibration from an imported backup: written by Save, dropped by Discard
  var pendingCal = null;
  function writeCal() {
    var lines = pendingCal;
    return exec('printf "%s\\n" ' + lines.map(function (l) { return "'" + l + "'"; }).join(' ') + ' > ' + DATA + '/charge_levels.conf && echo CALOK')
      .then(function (r) {
        if (r.errno === 0 && /CALOK/.test(r.stdout || '')) { pendingCal = null; return true; }
        snack('Settings saved, but the charger calibration could not be written. Press Save to try again.');
        return false;
      });
  }
  function dropCal() {
    if (!pendingCal) return;
    pendingCal = null;
    exec('cat ' + DATA + '/charge_levels.conf 2>/dev/null').then(function (r) { renderCal(r.stdout || ''); });
  }
  // one activity line per Save: what changed, with the names shown in the WebUI
  // what differs between two configs, as "Name: old \u2192 new" lines in the WebUI's own words
  function cfgDiff(a, b) {
    kpMaps();
    var ch = [];
    Object.keys(b).forEach(function (k) {
      if (k === 'cfg_ver' || String(a[k] == null ? '' : a[k]) === String(b[k] == null ? '' : b[k])) return;
      var f = FK[k], lbl = FL[k] || (f ? f.t : k);
      var v = function (x) {
        x = String(x == null ? '' : x);
        if ((f && f.type === 'toggle') || FB[k]) return x === '1' ? 'on' : x === '0' ? 'off' : x;
        if (f && f.o) { for (var i = 0; i < f.o.length; i++) if (f.o[i][0] === x) return f.o[i][1]; }
        if (x === '') return 'empty';
        return x.length > 24 ? x.slice(0, 22) + '\u2026' : x;
      };
      ch.push(lbl + ': ' + v(a[k]) + ' \u2192 ' + v(b[k]));
    });
    return ch;
  }
  function kpSaved(a, b) {
    var ch = cfgDiff(a, b);
    if (!ch.length) return;
    kpNote('Settings saved: ' + ch.length + (ch.length === 1 ? ' change' : ' changes'),
      ch.slice(0, 8).join('; ') + (ch.length > 8 ? '; +' + (ch.length - 8) + ' more' : ''), 'settings');
  }
  function save(quiet) {
    if (!HAS_KSU) return Promise.resolve(false);
    var lines = buildConfig().replace(/\n$/, '').split('\n').map(function (l) {
      return "'" + l.replace(/'/g, '') + "'";
    });
    var nkeys = buildConfig().split('\n').filter(function (l) { return /^[a-z0-9_]+=/.test(l); }).length;
    var D = DATA;
    var cmd =
      'mkdir -p ' + D + ' || { echo "cannot create ' + D + '" >&2; exit 2; }; ' +
      'printf "%s\\n" ' + lines.join(' ') + ' > ' + D + '/.cfg.tmp || { echo "write failed" >&2; exit 3; }; ' +
      'n=$(grep -c "^[a-z0-9_]*=" ' + D + '/.cfg.tmp); ' +
      '[ "$n" = "' + nkeys + '" ] || { echo "incomplete write ($n of ' + nkeys + ' keys)" >&2; rm -f ' + D + '/.cfg.tmp; exit 4; }; ' +
      'mv -f ' + D + '/.cfg.tmp ' + D + '/config.conf || { echo "rename failed" >&2; exit 5; }; ' +
      'chmod 644 ' + D + '/config.conf; echo SAVED';
    var before = copy(saved);
    return exec(cmd).then(function (r) {
      if (r.errno === 0 && /SAVED/.test(r.stdout)) {
        saved = copy(cfg);
        kpSaved(before, saved);
        F.forEach(refreshItem);
        ksRender();
        if (!quiet) snack('Saved. Restart to apply');
        if (pendingCal) return writeCal().then(function (ok) { updateDirty(); return ok; });
        updateDirty();
        return true;
      }
      var why = (r.stderr || r.stdout || '').trim().split('\n').pop();
      snack('Save failed: ' + (why || ('error ' + r.errno)) + '. Check free space, then try again.');
      return false;
    });
  }

  // Apply now: save if needed, then re-run only the changed live groups
  // (common/apply_now.sh). The applied keys also join last_applied.conf, so the bar and the
  // header pill stop asking for a restart for them; failed or boot-only keys stay pending.
  function liveParent(k) {
    for (var i = 0; i < F.length; i++) if (relKeys(F[i]).indexOf(k) >= 0) return F[i].k;
    return k;
  }
  function applyNow() {
    if (!HAS_KSU || applyingNow) return;
    var keys = pendingKeys().live.slice();
    if (!keys.length) { snack('Nothing to apply without a restart', true); return; }
    applyingNow = true;
    var btn = $('apply'), oldTxt = btn.textContent || 'Apply now';
    btn.disabled = true; btn.textContent = 'Applying\u2026';
    var done = function (msg, sticky) {
      applyingNow = false;
      btn.disabled = false; btn.textContent = oldTxt;
      if (msg) snack(msg, sticky);
      updateDirty();
    };
    var run = function () {
      var vals = {};
      keys.forEach(function (k) { vals[k] = cfg[k]; });
      snack('Applying settings\u2026');
      exec('sh /data/adb/modules/' + MODID + '/common/apply_now.sh ' + keys.join(' ')).then(function (r) {
        var sec = sections(r.stdout || '');
        if (r.errno !== 0 || sec.LIVE === undefined) {
          var why = String(r.stderr || '').trim().split('\n').pop();
          done('Apply failed' + (why ? ': ' + why : ' (error ' + r.errno + ')') + '. Your saved settings are kept.', true);
          return;
        }
        kpMaps();
        var liveSt = {}, raw = parseKV(sec.LIVE);
        Object.keys(raw).forEach(function (k) {
          var v = raw[k], i = v.indexOf('|');
          liveSt[k] = { state: i < 0 ? v : v.slice(0, i), det: i < 0 ? '' : v.slice(i + 1) };
          status[k] = liveSt[k];
        });
        var okKeys = [], bad = {};
        keys.forEach(function (k) {
          var pk = liveParent(k), st = liveSt[pk];
          if (st && st.state !== 'failed') okKeys.push(k);
          else bad[pk] = 1;
        });
        var badNames = Object.keys(bad).map(function (k) { return FK[k] ? FK[k].t : k; });
        var finish = function (remembered) {
          if (remembered) {
            okKeys.forEach(function (k) { last[k] = vals[k]; });
            kpNote('Settings applied now', badNames.length ? 'still needs a restart: ' + badNames.join(', ') : 'without a restart', 'settings');
          }
          F.forEach(refreshItem);
          ksRender();
          if (!remembered) done('Applied, but the result could not be remembered. Press Apply now again.', true);
          else if (badNames.length) done('Applied without a restart except: ' + badNames.join(', ') + '. Those still need a restart.', true);
          else done('Applied now' + (pendingKeys().boot.length ? '. Some changes still need a restart' : ''), false);
        };
        if (!okKeys.length) {
          F.forEach(refreshItem);
          ksRender();
          done('Nothing could be applied now. Those settings still need a restart.', true);
          return;
        }
        var cmd = 'D=' + DATA + '; L=$D/last_applied.conf; C=$D/config.conf; T=$D/.last.tmp; : > "$T"; ' +
          "grep -vE '^(" + okKeys.join('|') + ")=' \"$L\" 2>/dev/null >> \"$T\"; " +
          'for k in ' + okKeys.join(' ') + '; do v=$(sed -n "s/^$k=//p" "$C" | tail -n 1); printf \'%s=%s\\n\' "$k" "$v" >> "$T"; done; ' +
          'mv -f "$T" "$L" && chmod 644 "$L" && echo LASTOK';
        exec(cmd).then(function (rr) { finish(rr.errno === 0 && /LASTOK/.test(rr.stdout || '')); });
      });
    };
    if (isDirty()) {
      save(true).then(function (ok) { if (ok) run(); else done(null, false); });
    } else run();
  }
  $('apply').onclick = function () { applyNow(); };

  function reboot() { exec('sync; svc power reboot || reboot'); }

  // v1.0 stored levels instead of real values
  function migrate(c) {
    if (!c.cfg_ver) {
      var cap = { '1': '95', '2': '88', '3': '80' };
      var chg = { '1': '3000', '2': '2000', '3': '1500' };
      if (cap[c.cpu_cap]) c.cpu_cap = cap[c.cpu_cap];
      if (chg[c.charge_cool]) c.charge_cool = chg[c.charge_cool];
      if (c.doze_aggr === '1') c.doze_aggr = '2';
    }
    // v2.3.3 battery defaults: a value moves only while it still holds the old default,
    // anything the user chose is kept exactly as it is. cfg_ver 4 or newer has these,
    // so a config from a newer build is never migrated backwards.
    var cv = parseInt(c.cfg_ver, 10);
    if (!(cv >= 4)) {
      var mv = {
        cpu_cap: ['95', '88'], gpu_idle_timer: ['64', '20'],
        walt_hispeed_load: ['95', '99'], walt_up_rate: ['1000', '5000'],
        bg_uclamp: ['30', '25'],
        soff_radio_min: ['15', '5'], soff_data_min: ['10', '5'],
        vm_writeback: ['3000', '6000'], vm_stat_interval: ['10', '60'],
        vm_dirty_bg: ['10', '20'], vm_dirty: ['30', '40']
      };
      Object.keys(mv).forEach(function (k) { if (String(c[k]) === mv[k][0]) c[k] = mv[k][1]; });
      if (String(c.rr_active) === '120' && String(c.rr_idle) === '60') { c.rr_active = '0'; c.rr_idle = '0'; }
      c.cfg_ver = '4';
    }
    // v2.5.6: Background apps on little cores off by default with little-core based limits, GPU idle 64 ms
    if (!(parseInt(c.cfg_ver, 10) >= 5)) {
      // limits become a share of the little cores' top speed; values set by hand keep their old meaning
      var bu = String(c.bg_uclamp == null ? '' : c.bg_uclamp), bs = String(c.bg_sys_uclamp == null ? '' : c.bg_sys_uclamp);
      var own = ['', '0', '25'].indexOf(bu) < 0 || ['', '0', '50'].indexOf(bs) < 0;
      if (own) { if (c.bg_rel == null) c.bg_rel = '0'; }
      else { if (bu === '25') c.bg_uclamp = '80'; if (bs === '50') c.bg_sys_uclamp = '90'; }
      var mv5 = { gpu_idle_timer: ['20', '64'], gpu_idle_low: ['1', '0'], x_net: ['1', '0'] };
      Object.keys(mv5).forEach(function (k) { if (String(c[k]) === mv5[k][0]) c[k] = mv5[k][1]; });
      c.cfg_ver = '5';
    }
    // v2.5.7 (cfg_ver 6): Background apps on little cores and Scheduler and governor tuning are on by default;
    // a switch that still holds the old default (off) moves to on
    if (!(parseInt(c.cfg_ver, 10) >= 6)) {
      if (String(c.bg_cpuset) === '0') c.bg_cpuset = '1';
      if (String(c.x_sched) === '0') c.x_sched = '1';
      c.cfg_ver = '6';
    }
    // v2.5.9 (cfg_ver 7): Fewer background jobs on Strong, Aggressive Doze on Maximum, Adaptive refresh rate on;
    // a value that still holds the old default moves to the new one
    if (!(parseInt(c.cfg_ver, 10) >= 7)) {
      if (String(c.x_job_limit) === '0') c.x_job_limit = '2';
      if (String(c.doze_aggr) === '2') c.doze_aggr = '3';
      if (String(c.rr_adapt) === '0') c.rr_adapt = '1';
      c.cfg_ver = '7';
    }
    return c;
  }

  function load() {
    loadingCfg = true;
    var cmd = [
      'D=' + DATA,
      'echo @@CFG; cat $D/config.conf 2>/dev/null',
      'echo @@LAST; cat $D/last_applied.conf 2>/dev/null',
      'echo @@STATUS; cat $D/status.conf 2>/dev/null',
      'echo @@BOOT; cat $D/last_boot 2>/dev/null',
      'echo @@CAL; cat $D/charge_levels.conf 2>/dev/null',
      'echo @@CUSTOM; cat $D/custom_preset.conf 2>/dev/null',
      'echo @@CACHE; cat $D/cache_clean.last 2>/dev/null; echo; echo "check=$(cat $D/cache_clean.check 2>/dev/null)"; echo "skip=$(cat $D/cache_clean.skip 2>/dev/null)"',
      'echo @@FREQ; for p in /sys/devices/system/cpu/cpufreq/policy*; do echo "${p##*/}=$(cat $p/scaling_max_freq 2>/dev/null)|$(cat $p/cpuinfo_max_freq 2>/dev/null)"; done',
      'echo @@GPUF; K=/sys/class/kgsl/kgsl-3d0; if [ -d $K ]; then echo "list=$(cat $K/gpu_available_frequencies 2>/dev/null) $(cat $K/devfreq/available_frequencies 2>/dev/null)"; echo "now=$(cat $K/max_gpuclk 2>/dev/null)"; ' +
        'else for d in /sys/class/devfreq/*; do case "${d##*/}" in *mali*|*gpu*|*GPU*) if [ -f $d/available_frequencies ]; then echo "list=$(cat $d/available_frequencies)"; echo "now=$(cat $d/max_freq)"; break; fi ;; esac; done; fi',
      'echo @@ZRAM; Z=/sys/block/zram0; if [ -f $Z/disksize ]; then echo "algs=$(cat $Z/comp_algorithm 2>/dev/null)"; echo "size=$(cat $Z/disksize 2>/dev/null)"; echo "prio=$(grep "/zram0[[:space:]]" /proc/swaps | tr -s " \t" " " | cut -d " " -f5)"; fi',
      'echo @@INFO',
      'echo "model=$(getprop ro.product.marketname)"',
      'echo "model2=$(getprop ro.product.model)"',
      'echo "device=$(getprop ro.product.device)"',
      'echo "os=$(getprop ro.mi.os.version.incremental)"',
      'echo "inc=$(getprop ro.build.version.incremental)"',
      'echo "android=$(getprop ro.build.version.release)"',
      'echo "kernel=$(uname -r)"',
      'echo "ver=$(sed -n s/^version=//p /data/adb/modules/' + MODID + '/module.prop)"',
      'echo @@SENS'
    ].join('\n') + '\n' + sensCmd();
    return exec(cmd).then(function (r) {
      if (HAS_KSU && !String(r.stdout || '').trim()) {
        throw new Error((r.stderr || '').trim() || 'The module did not answer.');
      }
      var sec = sections(r.stdout);
      var d = defaults();
      var fileCfg = migrate(parseKV(sec.CFG));
      saved = {};
      var LISTS = { protect_pkgs: 1, wl_list: 1, bg_block_pkgs: 1, bg_data_pkgs: 1, app_disable_pkgs: 1, x_cache_keep_pkgs: 1, game_mode_pkgs: 1, chg_pause_game_pkgs: 1, rr_app_pkgs: 1 };
      Object.keys(d).forEach(function (k) {
        var v = fileCfg[k];
        saved[k] = (v !== undefined && (v !== '' || LISTS[k])) ? v : d[k];
      });
      cfg = copy(saved);
      // keep the version of a config from a newer build: Save must not downgrade it
      cfg.cfg_ver = fileCfg.cfg_ver || CFG_VER;
      saved.cfg_ver = cfg.cfg_ver;
      last = migrate(parseKV(sec.LAST));
      delete last.cfg_ver;
      status = {};
      var sraw = parseKV(sec.STATUS);
      Object.keys(sraw).forEach(function (k) {
        var v = sraw[k], i = v.indexOf('|');
        status[k] = { state: i < 0 ? v : v.slice(0, i), det: i < 0 ? '' : v.slice(i + 1) };
      });
      freqNow = parseKV(sec.FREQ);
      fillGpu(parseKV(sec.GPUF));
      fillZram(parseKV(sec.ZRAM));
      if (rrMemo) fillRr(rrMemo);
      var cu = parseKV(sec.CUSTOM);
      CUSTOM = Object.keys(cu).length ? cu : null;
      renderPresets();
      var info = parseKV(sec.INFO);
      if (HAS_KSU) {
        $('dev').textContent = (info.model || info.model2 || 'Unknown device') + (info.device ? ' (' + info.device.charAt(0).toUpperCase() + info.device.slice(1) + ')' : '');
        $('devsub').textContent = [
          info.os ? 'HyperOS ' + info.os : (info.inc ? 'Build ' + info.inc : ''),
          info.android ? 'Android ' + info.android : '',
          info.kernel ? 'Kernel ' + info.kernel : ''
        ].filter(Boolean).join(', ');
        if (info.ver) document.querySelectorAll('[data-ver]').forEach(function (v) { v.textContent = info.ver; });
        if (info.ver) document.querySelectorAll('[data-verlong]').forEach(function (v) { v.textContent = 'v' + info.ver.replace(/^v/i, '') + ' by Yudharn'; });
        if (info.ver) whatsNew(info.ver);
      } else {
        $('dev').textContent = 'Not connected';
        $('devsub').textContent = '';
        $('demo').hidden = false;
      }
      showSens(parseKV(sec.SENS));
      renderCal(sec.CAL);
      renderCache(sec.CACHE);
      renderSummary(sec.BOOT);
      syncInputs();
      $('loaderr').hidden = true;
      // values normalised on load (clamping) are not "unsaved changes"
      saved = copy(cfg);
      loadingCfg = false;
      updateDirty();
      loadSecondary();
    }).catch(function (e) {
      loadingCfg = false;
      $('dev').textContent = 'Settings not loaded';
      $('devsub').textContent = '';
      $('loaderr-msg').textContent = (e && e.message ? e.message : 'The module did not answer.') +
        ' Check that HyperCool is installed, then try again.';
      $('loaderr').hidden = false;
    });
  }

  /* what the first paint does not need runs after it, the quick reads first and the slow ones (dumpsys)
     last: each exec is a new root shell, and all of them at once starve the first read */
  var rrMemo = null, dxFirst = true;
  try {
    var rrc = parseKV(localStorage.getItem('hc_rr') || '');
    if (rrc.modes) rrMemo = rrc;
  } catch (e) { /* no storage */ }
  function loadRr() {
    if (!HAS_KSU) return Promise.resolve();
    return execBg('rr', 'echo "modes=$(dumpsys display 2>/dev/null | grep -m 1 -i supportedModes | grep -o "fps=[0-9]*" | cut -d= -f2 | sort -un | tr "\\n" " ")"').then(function (r) {
      var o = parseKV(r.stdout);
      if (!o.modes || (rrMemo && String(rrMemo.modes).trim() === o.modes.trim())) return;
      rrMemo = o;
      try { localStorage.setItem('hc_rr', 'modes=' + o.modes); } catch (e) { /* no storage */ }
      fillRr(o);
      syncInputs();
    });
  }
  function loadSecondary() {
    function safe(p) { return Promise.resolve(p).catch(function () {}); }
    var quick = [safe(loadBcal()), safe(loadKeepers(true))];
    if (dxFirst) { dxFirst = false; quick.push(safe(dxPoll())); }
    monetRefresh();
    Promise.all(quick).then(function () { safe(loadRr()); safe(loadDrain()); safe(artCaps()); });
  }

  function sensCmd() {
    return [
      'B=/sys/class/power_supply/battery',
      'echo "btemp=$(cat $B/temp 2>/dev/null)"',
      'echo "bfull=$(cat $B/charge_full 2>/dev/null || cat /sys/class/power_supply/bms/charge_full 2>/dev/null)"',
      'echo "bdes=$(cat $B/charge_full_design 2>/dev/null || cat /sys/class/power_supply/bms/charge_full_design 2>/dev/null)"',
      'echo "bsoh=$(cat $B/soh 2>/dev/null || cat $B/state_of_health 2>/dev/null || cat /sys/class/qcom-battery/soh 2>/dev/null)"'
    ].join('\n');
  }

  function showSens(s) {
    var bt = parseInt(s.btemp, 10);
    $('btemp').innerHTML = isNaN(bt) ? '\u2013' : (bt / 10).toFixed(1) + '<small>\u2009°C</small>';
    // battery health: full-charge capacity in mAh (fuel gauge estimate), % = full / design (or the gauge's own soh)
    var full = mAh(s.bfull), des = mAh(s.bdes), soh = +s.bsoh;
    var pct = full && des ? Math.round(full / des * 100) : (soh > 0 && soh <= 100 ? Math.round(soh) : 0);
    $('bcap').innerHTML = full ? Math.round(full) + '<small>\u2009mAh</small>' : '\u2013';
    $('bstat').textContent = pct ? 'Health ' + pct + '%' : 'Health';
    $('bcap').style.color = pct && pct < 80 ? 'var(--warn)' : '';
    $('btemp').style.color = (!isNaN(bt) && bt >= 420) ? 'var(--bad)' : (!isNaN(bt) && bt >= 380 ? 'var(--warn)' : '');
  }

  /* idle drain (screen off) */
  // Android's own battery statistics since the last full charge: no keeper needed
  // since-last-charge totals, plus today's screen-off discharge steps (Android 16 prints the daily
  // step history first, so both are read with awk in one pass)
  var DRAIN_CMD = 'if command -v timeout >/dev/null 2>&1; then timeout 25 dumpsys batterystats 2>/dev/null; else dumpsys batterystats 2>/dev/null; fi | awk \'' +
    // "Daily stats:" holds the step lists of past days: dst = 1 inside it, 2 after it
    '/^Daily stats:/ { dst = 1; next } ' +
    'dst == 1 && /^[^ \t]/ { dst = 2; dy = "" } ' +
    // every 1% drop since unplug with its duration; only steps spent fully with the screen off / AOD
    'dst != 1 && /^ *Discharge step durations:/ && !ds { ds = 1; ins = 1; print "steplist=1"; next } ' +
    'dst != 1 && /^ *Charge step durations:/ { print "steplist=1" } ' +
    'ins && /^ *#[0-9]+:/ { print "step=" $0; next } ' +
    'ins { ins = 0 } ' +
    '/Current daily discharge step durations:/ { cur = 1; next } ' +
    'cur && /step durations:/ { cur = 0 } ' +
    'cur && !dso && /Discharge screen off time:/ { sub(/.*Discharge screen off time: */, ""); print "dso=" $0; dso = 1 } ' +
    '!tso && /Time on battery screen off:/ { print; tso = 1 } ' +
    '!ads && /Amount discharged while screen off:/ { print; ads = 1 } ' +
    '!sod && /Screen off discharge:/ { print; sod = 1 } ' +
    '!cap && /Estimated battery capacity:/ { print; cap = 1 } ' +
    // past days (Android keeps about 10): every 1% step with the screen off / AOD, and Android's
    // own per-day estimate as a fallback when a ROM prints no step list
    '/^ *Daily from / { dy = $0; sub(/.*Daily from */, "", dy); sub(/:[ \t]*$/, "", dy); dyd = 0; next } ' +
    'dy && /Discharge step durations:/ { dyd = 1; next } ' +
    'dy && dyd && /^ *#[0-9]+:/ { if ($0 ~ /screen-(off|doze)/) print "dstep=" dy "|" $2; next } ' +
    'dy && dyd { dyd = 0 } ' +
    'dy && /Discharge screen (off|doze|doze-suspend) time:/ { l = $0; sub(/^ */, "", l); print "dday=" dy "|" l } ' +
    'tso && ads && dso && ds && !ins && dst != 1 { exit }\'; ' +
    'echo "design=$(cat /sys/class/power_supply/battery/charge_full_design 2>/dev/null || cat /sys/class/power_supply/bms/charge_full_design 2>/dev/null)"; ' +
    'echo "bstat=$(cat /sys/class/power_supply/battery/status 2>/dev/null)"; ' +
    'echo "lvl=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)"; ' +
    'echo "plug=$(cat /sys/class/power_supply/usb/online /sys/class/power_supply/ac/online /sys/class/power_supply/wireless/online 2>/dev/null | tr -d "\\n")"';
  function durH(t) {
    var h = 0, m;
    // "12h 39m 3s 0ms" and the compact "+1h2m3s4ms" of the step list
    var re = /(\d+)(ms|d|h|m|s)(?![a-z])/g;
    while ((m = re.exec(t))) h += +m[1] * ({ d: 24, h: 1, m: 1 / 60, s: 1 / 3600, ms: 0 })[m[2]];
    return h;
  }
  function parseDrain(txt) {
    var o = { hours: 0, pct: null };
    String(txt || '').split('\n').forEach(function (l) {
      var m;
      if ((m = /Time on battery screen off:\s*([^(]+)/.exec(l)) && !o.hours) o.hours = durH(m[1]);
      else if ((m = /Amount discharged while screen off:\s*(\d+)/.exec(l)) && o.pct === null) o.pct = +m[1];
      else if ((m = /Screen off discharge:\s*([\d.]+)\s*mAh/.exec(l)) && o.mah == null) o.mah = +m[1];
      else if ((m = /Estimated battery capacity:\s*([\d.]+)/.exec(l)) && !o.cap) o.cap = +m[1];
      else if ((m = /^design=(\d+)/.exec(l))) { var d = +m[1]; if (d) o.cap = o.cap || (d > 100000 ? d / 1000 : d); }
      else if ((m = /^dso=([^(]+)\(from (\d+) steps?\)/.exec(l))) { o.stepH = durH(m[1]); o.steps = +m[2]; }
      else if ((m = /^step=\s*#\d+:\s*(\S+)\s+to\s+(\d+)(.*)/.exec(l))) (o.st = o.st || []).push({ h: durH(m[1]), lv: +m[2], off: /screen-(off|doze)/.test(m[3]) });
      else if ((m = /^lvl=(\d+)/.exec(l))) o.lvl = +m[1];
      else if (/^steplist=1/.test(l)) o.stepsSeen = true;
      else if ((m = /^dstep=(\S+) to (\S+)\|(\S+)/.exec(l))) {
        var sk = m[1] + ' ' + m[2], sd = (o.days = o.days || {})[sk] = o.days[sk] || { from: m[1], to: m[2], n: 0, h: 0, en: 0, eh: 0 };
        sd.n++; sd.h += durH(m[3]);
      }
      else if ((m = /^dday=(\S+) to (\S+)\|Discharge screen \S+ time:\s*([^(]+)\(from (\d+) steps?\)/.exec(l))) {
        // Android: the time for 100% at the average step of that kind, so one step = time / 100
        var dk = m[1] + ' ' + m[2], dd = (o.days = o.days || {})[dk] = o.days[dk] || { from: m[1], to: m[2], n: 0, h: 0, en: 0, eh: 0 };
        dd.en += +m[4]; dd.eh += durH(m[3]) / 100 * +m[4];
      }
      else if ((m = /^bstat=(.*)/.exec(l))) o.bstat = m[1].trim();
      else if ((m = /^plug=(.*)/.exec(l))) o.plug = /1/.test(m[1]);
    });
    // plugged in: the count starts again at unplug
    if (/^(Charging|Full)$/i.test(o.bstat || '') || o.plug) { o.charging = true; return o; }
    // Android's step list (#0 = newest) is not cleared at every charge: walk back from now and stop
    // at the first step that is not one % above the next one (the battery was charged in between)
    var prev = o.lvl ? o.lvl - 1 : -1;
    (o.st || []).every(function (x) {
      if (prev >= 0 && x.lv <= prev) return false;
      prev = x.lv;
      if (x.off) { o.sn = (o.sn || 0) + 1; o.sh = (o.sh || 0) + x.h; }
      return true;
    });
    // 1% steps taken fully with the screen off since the last unplug: rate = steps / their time
    // shown from the first 1% drop with the screen off
    if (o.sn >= 1 && o.sh > 0) { o.rate = o.sn / o.sh; o.src = 'steps'; return o; }
    // Android keeps this list since the last unplug; without it there is nothing new to show yet
    if (o.stepsSeen) { o.pct = null; return o; }
    var amt = o.pct;
    // the screen-off mAh counter is wrong on some ROMs: only used to refine a matching % count
    if (amt >= 1 && o.mah != null && o.cap) {
      var mp = o.mah / o.cap * 100;
      if (Math.abs(mp - amt) < 1) o.pct = mp;
    }
    // ROMs without the step list: Android's screen-off counter since the last full charge
    if (o.hours > 0 && amt >= 1) { o.src = 'charge'; return o; }
    if (o.hours >= 1 && amt === 0 && !o.sn) { o.src = 'charge'; return o; }
    o.pct = null;
    return o;
  }
  // the newest drain measured in the last 2 days (Recent activity): a screen-off period counted by the
  // keeper or a day of Android's daily stats, shown while the count since unplugging has no result yet
  function lastDrain() {
    var now = Date.now(), all = kpAll || [];
    for (var i = all.length - 1; i >= 0; i--) {
      var e = all[i];
      if (e.k !== 'drain' && e.k !== 'idle') continue;
      var m = /^(?:Screen-off drain|Idle drain) (<?)([\d.]+)%\/h/.exec(e.a || '');
      if (!m) continue;
      var at = Date.parse(kpKey(e.t, e.y).replace(/^(\d{4})-(\d\d-\d\d) /, '$1-$2T'));
      if (!(at > 0) || now - at > 2 * 86400000) return null;
      var len = e.k === 'drain' ? String(e.r || '').split(':')[0] : 'Android daily stats';
      return { lt: m[1], v: +m[2], when: e.t.slice(0, 11), what: len };
    }
    return null;
  }
  var drainArgs = null;
  function drainLast(intro, rest) {
    var lb = lastDrain();
    if (!lb) return false;
    $('idrain').innerHTML = (lb.lt ? '&lt;' : '') + lb.v.toFixed(2) + '<small>\u2009%/h</small>';
    $('idrain').style.color = lb.lt ? '' : (lb.v > 2 ? 'var(--bad)' : (lb.v > 1 ? 'var(--warn)' : ''));
    $('idle').innerHTML = intro + 'Last measured: <b>' + (lb.lt ? 'under ' : '') + lb.v.toFixed(2) + '% per hour</b> (' + esc(lb.when) +
      (lb.what ? ', ' + esc(lb.what) : '') + '). ' + rest;
    return true;
  }
  function showDrain(o, err) {
    drainArgs = [o, err];
    var el = $('idle');
    if (!HAS_KSU) {
      $('idrain').textContent = '\u2013';
      $('idrain').style.color = '';
      el.textContent = '';
      return;
    }
    if (err) {
      $('idrain').textContent = '\u2013';
      $('idrain').style.color = '';
      el.textContent = 'Could not read the battery stats. Try again in a moment.';
      return;
    }
    var intro = '<b>Idle drain</b> is how fast the battery drops with the screen off, from Android battery stats. Under 1% per hour is good. ';
    if (o && o.src === 'steps') {
      var sr = o.rate;
      $('idrain').innerHTML = sr.toFixed(2) + '<small>\u2009%/h</small>';
      $('idrain').style.color = sr > 2 ? 'var(--bad)' : (sr > 1 ? 'var(--warn)' : '');
      el.innerHTML = intro + 'About <b>' + sr.toFixed(2) + '% per hour</b>, <b>' + o.sn + '%</b> lost in <b>' +
        o.sh.toFixed(1) + ' h</b> screen off since you unplugged.';
      return;
    }
    if (o && o.charging) {
      if (drainLast(intro, 'Charging now: a new count starts when you unplug.')) return;
      $('idrain').textContent = '\u2013';
      $('idrain').style.color = '';
      el.innerHTML = intro + 'Charging now: the count starts again when you unplug.';
      return;
    }
    if (o && o.stepsSeen && o.pct === null) {
      if (drainLast(intro, 'The count since you unplugged shows after the battery drops 1% with the screen off.')) return;
      $('idrain').textContent = '\u2013';
      $('idrain').style.color = '';
      el.innerHTML = intro + 'Counting since you unplugged: shows after the battery drops 1% with the screen off.';
      return;
    }
    if (!o || o.pct === null || (o.pct < 1 && o.hours < 1)) {
      if (o && drainLast(intro, 'The count since the last full charge shows after the battery drops 1% with the screen off.')) return;
      $('idrain').textContent = '\u2013';
      el.innerHTML = intro + 'Shows after the battery drops 1% with the screen off' +
        (o && o.hours > 0 ? ' (' + Math.round(o.hours * 60) + ' min screen off so far).' : '.');
      $('idrain').style.color = '';
      return;
    }
    // Android counts whole percent steps: 0% after a short time only gives an upper bound
    if (o.pct < 1) {
      var ub = 1 / o.hours;
      $('idrain').innerHTML = '&lt;' + ub.toFixed(2) + '<small>\u2009%/h</small>';
      $('idrain').style.color = '';
      el.innerHTML = intro + 'Under <b>' + ub.toFixed(2) + '% per hour</b>, less than 1% lost in <b>' +
        o.hours.toFixed(1) + ' h</b> screen off (since the last full charge).';
      return;
    }
    var rate = o.pct / o.hours;
    $('idrain').innerHTML = rate.toFixed(rate < 10 ? 2 : 1) + '<small>\u2009%/h</small>';
    $('idrain').style.color = rate > 2 ? 'var(--bad)' : (rate > 1 ? 'var(--warn)' : '');
    el.innerHTML = intro + 'About <b>' + rate.toFixed(2) + '% per hour</b>, total <b>' +
      o.hours.toFixed(1) + ' h</b> screen off, <b>' + (Math.round(o.pct * 10) / 10) + '%</b> battery lost' +
      (o.src === 'today' ? ' (today, ' + o.steps + ' screen-off steps).' : ' (since the last full charge).');
  }
  var drainCached = false;
  function loadDrain() {
    if (!HAS_KSU) { showDrain(null); return Promise.resolve(); }
    // the last reading (under 6 h old) is shown at once while the slow dumpsys runs again
    if (!drainCached) {
      drainCached = true;
      try {
        var dc = JSON.parse(localStorage.getItem('hc_drain') || 'null');
        if (dc && dc.s && Date.now() - dc.t < 21600000) { var co = parseDrain(dc.s); showDrain(co); kpDays(co.days); }
      } catch (e) { /* no storage or old data */ }
    }
    return execBg('drain', DRAIN_CMD).then(function (r) {
      var o = parseDrain(r.stdout);
      showDrain(o, r.errno ? (r.stderr || '').trim() : '');
      kpDays(o.days);
      try { if (!r.errno && r.stdout) localStorage.setItem('hc_drain', JSON.stringify({ t: Date.now(), s: r.stdout })); } catch (e) { /* no storage */ }
    });
  }

  /* battery calibration */
  var BCAL_ACTIVE = { discharge: 1, charge: 1, hold: 1 };
  function bcalKeeper(m) {
    var x = m + '/common/bcal_watch.sh';
    return 'if command -v setsid >/dev/null 2>&1; then setsid nohup sh ' + x + ' >/dev/null 2>&1 </dev/null & ' +
      'else nohup sh ' + x + ' >/dev/null 2>&1 </dev/null & fi; ';
  }
  function bcalCmd() {
    var m = '/data/adb/modules/' + MODID;
    return 'D=' + DATA + '; B=/sys/class/power_supply/battery; cat $D/bcal.state 2>/dev/null; ' +
      'echo "now_lvl=$(cat $B/capacity 2>/dev/null)"; echo "now_st=$(cat $B/status 2>/dev/null)"; ' +
      'echo "now_plug=$(cat /sys/class/power_supply/usb/online /sys/class/power_supply/ac/online /sys/class/power_supply/wireless/online 2>/dev/null | tr -d "\\n")"; ' +
      'echo "now=$(date +%s)"; p=$(cat $D/bcal_watch.pid 2>/dev/null); ' +
      // a calibration in progress whose keeper is gone (killed by the system): start it again
      'if grep -qE "^phase=(discharge|charge|hold)$" $D/bcal.state 2>/dev/null && ! { [ -n "$p" ] && grep -q bcal_watch /proc/$p/cmdline 2>/dev/null; }; then ' +
      bcalKeeper(m) + 'fi';
  }
  function bcalMah(v) { var n = +v; if (!n) return 0; return Math.round(n > 100000 ? n / 1000 : n); }
  function bcalShow(o) {
    var ph = o.phase || '', lv = +o.now_lvl || 0;
    var plug = /^(Charging|Full)$/i.test(o.now_st || '') || /1/.test(o.now_plug || '');
    var act = !!BCAL_ACTIVE[ph], st = '', step = -1;
    if (ph === 'discharge') {
      step = 0;
      st = 'Step 1 of 3: use the phone until the battery is at 5% (now ' + lv + '%).' +
        (plug ? ' <b>Unplug the charger</b>: the battery has to drop to 5% first.' : '');
    } else if (ph === 'charge') {
      step = 1;
      st = 'Step 2 of 3: charge to 100% without unplugging (now ' + lv + '%).' + (plug ? '' : ' <b>Plug in the charger now.</b>');
    } else if (ph === 'hold') {
      step = 2;
      var nw = +o.now || 0, cap = 3600 - (nw - (+o.full || 0)), fin = +o.fullst ? 300 - (nw - +o.fullst) : cap;
      var left = Math.max(1, Math.ceil(Math.min(cap, fin) / 60));
      st = 'Step 3 of 3: ' + (+o.fullst ? 'charging finished, keep the charger plugged in for about ' + left + ' more min.' :
        'battery at 100%, keep the charger plugged in until charging finishes (at most ' + left + ' more min).');
    } else if (ph === 'done') {
      var c0 = bcalMah(o.cap0), c1 = bcalMah(o.cap1), dt = +o.end ? new Date(+o.end * 1000).toLocaleDateString() : '';
      st = 'Last calibration' + (dt ? ' ' + esc(dt) : '') + ': done' +
        (c0 && c1 ? ', full charge capacity from ' + c0 + ' to ' + c1 + ' mAh' : '') + '.' +
        (+o.breaks ? ' Charging was interrupted ' + o.breaks + ' time(s), run it again for the best result.' : '') +
        (o.early === '1' ? ' The charger was unplugged before charging finished.' : '');
    } else if (ph === 'cancel') {
      st = 'Last calibration was cancelled.';
    } else {
      st = 'Not started.';
    }
    $('bcal-st').innerHTML = st;
    [].forEach.call($('bcal-steps').children, function (li, i) {
      li.className = step < 0 ? '' : (i < step ? 'ok' : (i === step ? 'cur' : ''));
    });
    $('bcal-delrow').style.display = act ? 'none' : '';
    $('bcal-btn').textContent = act ? 'Cancel calibration' : 'Start';
    $('bcal-btn').className = 'btn ' + (act ? 'tonal' : 'fill');
    $('bcal-btn').dataset.act = act ? '1' : '';
  }
  function loadBcal() {
    if (!HAS_KSU) { bcalShow({}); return Promise.resolve(); }
    return exec(bcalCmd()).then(function (r) { bcalShow(parseKV(r.stdout)); });
  }
  function bcalStart() {
    var del = $('bcal-del').checked, m = '/data/adb/modules/' + MODID;
    exec('D=' + DATA + '; B=/sys/class/power_supply/battery; ' +
      'c=$(cat $B/charge_full 2>/dev/null || cat /sys/class/power_supply/bms/charge_full 2>/dev/null); l=$(cat $B/capacity 2>/dev/null); ' +
      'dumpsys batterystats --reset >/dev/null 2>&1; ' +
      (del ? 'touch $D/bcal_delstats; ' : 'rm -f $D/bcal_delstats; ') +
      'printf "phase=discharge\\nstart=%s\\ncap0=%s\\nlvl0=%s\\n" "$(date +%s)" "$c" "$l" > $D/bcal.state; ' +
      bcalKeeper(m) + 'sleep 1; echo OK').then(function (r) {
      snack(/OK/.test(r.stdout || '') ? 'Battery calibration started' + (del ? ', stats files go at the next reboot' : '')
        : 'Couldn\'t start calibration. Check that the battery is above 5% and that the charger is unplugged (the first step runs the phone down to 5%), then try again.');
      loadBcal();
    });
  }
  function bcalCancel() {
    exec('D=' + DATA + '; p=$(cat $D/bcal_watch.pid 2>/dev/null); ' +
      '[ -n "$p" ] && grep -q bcal_watch /proc/$p/cmdline 2>/dev/null && kill $p; rm -f $D/bcal_watch.pid $D/bcal_delstats; ' +
      'sed -i "s/^phase=.*/phase=cancel/" $D/bcal.state 2>/dev/null; echo OK').then(function () {
      snack('Calibration cancelled');
      loadBcal();
    });
  }
  $('bcal-delrow').innerHTML = '<label>Also delete batterystats.bin at the next reboot (clears the battery usage history in Settings)</label>' + swHtml('bcal-del', 'Delete batterystats.bin at the next reboot');
  $('bcal-btn').onclick = function () {
    if (!HAS_KSU) return;
    if ($('bcal-btn').dataset.act) {
      modal('Cancel battery calibration?', '<p>Bypass Charging works again right away. You can start a new calibration any time.</p>',
        [{ label: 'Keep going' }, { label: 'Cancel calibration', primary: true, fn: bcalCancel }]);
      return;
    }
    modal('Start battery calibration?',
      '<p>1. Use the phone normally until the battery is at <b>5%</b> (not 0%).</p>' +
      '<p>2. Charge to <b>100% without unplugging</b>.</p>' +
      '<p>3. Keep it plugged in <b>until charging finishes</b> (usually 20&ndash;40 min, at most 1 h).</p>' +
      '<p>HyperCool sends a notification at each step. Android battery stats are reset now, and Bypass Charging waits until the calibration ends. ' +
      'If your phone has Optimized / Smart charging, turn it off until it is done.</p>',
      [{ label: 'Not now' }, { label: 'Start', primary: true, fn: bcalStart }]);
  };

  /* battery check */
  var BC_CMD = [
    'for d in battery bms battery_ext; do P=/sys/class/power_supply/$d; [ -d $P ] || continue; ' +
      'for n in health cycle_count charge_full charge_full_design capacity temp voltage_now current_now technology status charge_counter soh state_of_health; do ' +
      '[ -f $P/$n ] && echo "$d.$n=$(cat $P/$n 2>/dev/null)"; done; done',
    'for n in soh cycle_count; do [ -f /sys/class/qcom-battery/$n ] && echo "qcb.$n=$(cat /sys/class/qcom-battery/$n 2>/dev/null)"; done',
    'dumpsys battery 2>/dev/null | sed -n "s/^ *\\([A-Za-z][A-Za-z ]*\\): \\(.*\\)$/db.\\1=\\2/p"',
    // Android's own learned capacity (battery stats) and the health HAL (Android 14+, often not allowed)
    'T=""; command -v timeout >/dev/null 2>&1 && T="timeout 8"; $T dumpsys batterystats --charged 2>/dev/null | sed -nE "s/^ *(Last|Min|Max) learned battery capacity: *([0-9]+).*/bs.\\1=\\2/p" | head -n 3',
    'T=""; command -v timeout >/dev/null 2>&1 && T="timeout 4"; $T dumpsys android.hardware.health.IHealth/default 2>/dev/null | sed "s/ *[:=] */=/g" | tr -s " ,{}" "\\n" | sed -n "s/^[A-Za-z]*[Ss]tate[Oo]f[Hh]ealth=\\(-*[0-9][0-9]*\\)$/hal.soh=\\1/p; s/^[A-Za-z]*[Mm]anufacturing[Dd]ate[Ss]econds=\\([0-9][0-9]*\\)$/hal.mfd=\\1/p" | head -n 2',
    '[ -s ' + DATA + '/cap.log ] && { n=0; while IFS="|" read -r t a b m; do n=$((n + 1)); echo "cap.$n=$m"; done < ' + DATA + '/cap.log; }; true'
  ].join('\n');
  var HEALTH = { 1: 'Unknown', 2: 'Good', 3: 'Overheat', 4: 'Dead', 5: 'Over voltage', 6: 'Failure', 7: 'Cold' };
  // dumpsys battery prints the health as a word ("GOOD"), some kernels print the number
  var HEALTH_WORD = { unknown: 'Unknown', good: 'Good', overheat: 'Overheat', dead: 'Dead',
    'over voltage': 'Over voltage', overvoltage: 'Over voltage', failure: 'Failure', cold: 'Cold' };
  function healthName(v) {
    var s = String(v == null ? '' : v).trim().toLowerCase();
    if (!s) return '';
    if (HEALTH[s]) return HEALTH[s];
    if (HEALTH_WORD[s]) return HEALTH_WORD[s];
    return s.charAt(0).toUpperCase() + s.slice(1);
  }
  function pick(b, keys) {
    for (var i = 0; i < keys.length; i++) { var v = b[keys[i]]; if (v != null && String(v).trim() !== '') return String(v).trim(); }
    return '';
  }
  function mAh(v) { var n = +v; if (!n || n < 0) return 0; return n > 100000 ? n / 1000 : n; }
  function runBattery() {
    $('bc-run').disabled = true;
    $('bc-run').textContent = 'Reading battery\u2026';
    exec(BC_CMD).then(function (r) {
      var b = parseKV(r.stdout);
      // a command that failed or printed nothing is an error, not "the kernel has no sensors"
      if (r.errno || !Object.keys(b).length) throw new Error((r.stderr || '').trim() || 'The command did not answer.');
      var rows = [], na = 'not reported by this kernel';
      var hs = pick(b, ['battery.health', 'bms.health']), hd = healthName(pick(b, ['db.health']));
      var full = mAh(pick(b, ['battery.charge_full', 'bms.charge_full', 'battery_ext.charge_full']));
      var des = mAh(pick(b, ['battery.charge_full_design', 'bms.charge_full_design', 'battery_ext.charge_full_design']));
      var soh = pick(b, ['battery.soh', 'battery.state_of_health', 'bms.soh', 'qcb.soh']);
      var pct = full && des ? Math.round(full / des * 1000) / 10 : (soh ? +soh : 0);
      var cyc = pick(b, ['battery.cycle_count', 'bms.cycle_count', 'qcb.cycle_count', 'battery_ext.cycle_count']);
      var lvl = pick(b, ['battery.capacity', 'db.level']);
      var st = pick(b, ['battery.status']);
      var t = +pick(b, ['battery.temp', 'db.temperature']);
      var uv = +pick(b, ['battery.voltage_now']), dv = +pick(b, ['db.voltage']);
      var volt = uv ? (uv > 100000 ? uv / 1e6 : uv / 1000) : (dv ? dv / 1000 : 0);
      var cur = +pick(b, ['battery.current_now', 'bms.current_now']);
      var ma = cur ? Math.round(Math.abs(cur) >= 10000 ? Math.abs(cur) / 1000 : Math.abs(cur)) : 0;
      var cc = mAh(pick(b, ['battery.charge_counter', 'db.Charge counter']));
      var tech = pick(b, ['battery.technology', 'db.technology']);
      rows.push(['Health', (hs || hd || na) + (hs && hd && hs !== hd ? ' (Android: ' + hd + ')' : '')]);
      rows.push(['Battery health (capacity)', pct ? pct + '%' + (pct < 80 ? ', worn, replacement advised' : '') : na]);
      rows.push(['Full charge capacity', full ? Math.round(full) + ' mAh' : na]);
      rows.push(['Design capacity', des ? Math.round(des) + ' mAh' : na]);
      rows.push(['Cycle count', cyc || na]);
      rows.push(['Level', lvl ? lvl + '%' + (st ? ', ' + st : '') : na]);
      if (cc) rows.push(['Charge left', Math.round(cc) + ' mAh']);
      rows.push(['Temperature', t ? (t / 10).toFixed(1) + ' \u00b0C' : na]);
      rows.push(['Voltage', volt ? volt.toFixed(2) + ' V' : na]);
      rows.push(['Current', ma ? ma + ' mA' + (st ? ' (' + st.toLowerCase() + ')' : '') : na]);
      rows.push(['Technology', tech || na]);
      // Android's learned capacity, the health HAL and the capacity measured by HyperCool from charges
      var bl = +pick(b, ['bs.Last']), bmn = +pick(b, ['bs.Min']), bmx = +pick(b, ['bs.Max']);
      if (bl > 0) rows.push(['Learned capacity (Android)', bl + ' mAh' + (bmn > 0 && bmx > 0 && bmn !== bmx ? ' (' + bmn + '\u2013' + bmx + ')' : '') + (des ? ', ' + Math.round(bl / des * 1000) / 10 + '% of design' : '')]);
      var hsoh = +pick(b, ['hal.soh']);
      if (hsoh > 0 && hsoh <= 100) rows.push(['State of health (Android)', hsoh + '%']);
      var hmf = +pick(b, ['hal.mfd']);
      if (hmf > 1e9) rows.push(['Battery made', new Date(hmf * 1000).toLocaleDateString()]);
      var cm = Object.keys(b).filter(function (k) { return /^cap\.\d+$/.test(k); }).map(function (k) { return +b[k]; }).filter(function (v) { return v >= 1000 && v <= 20000; }).sort(function (x, y) { return x - y; });
      if (cm.length) {
        var med = cm.length % 2 ? cm[(cm.length - 1) / 2] : Math.round((cm[cm.length / 2 - 1] + cm[cm.length / 2]) / 2);
        rows.push(['Measured from your charges', med + ' mAh' + (des ? ', ' + Math.round(med / des * 1000) / 10 + '% of design' : '') + ' (' + cm.length + ' charge' + (cm.length > 1 ? 's' : '') + ' of 30% or more)']);
      } else if (cfg.bat_hist === '1') {
        rows.push(['Measured from your charges', 'after the first charge of 30% or more']);
      }
      var head = pct ? 'Battery health ' + pct + '%' : (hs || hd ? 'Battery ' + (hs || hd) : 'Battery check');
      modal(head, '<div class="bcpop"><table>' +
        rows.map(function (x) { return '<tr><td>' + esc(x[0]) + '</td><td>' + esc(String(x[1])) + '</td></tr>'; }).join('') +
        '</table><div class="hint">Checked ' + esc(new Date().toLocaleTimeString()) +
        (full && des ? '. Battery health is the fuel gauge\u2019s full-charge estimate divided by the design capacity' : '') + '</div></div>',
        [{ label: 'Run again', fn: runBattery }, { label: 'Close', primary: true }]);
    }).catch(function (e) {
      modal('Battery check failed', '<p>Couldn\'t read the battery sensors. ' + esc(e && e.message ? e.message : 'The command did not answer.') +
        '</p><p>Check that HyperCool is installed and the KernelSU manager is working, then try again.</p>',
        [{ label: 'Close' }, { label: 'Try again', primary: true, fn: runBattery }]);
    }).then(function () {
      $('bc-run').disabled = false;
      $('bc-run').textContent = 'Check battery';
    });
  }
  $('bc-run').onclick = function () {
    if (!HAS_KSU) return;
    runBattery();
  };

  /* top battery use */
  var TD_KIND = { app: 'User app', system: 'System app', core: 'System service', hw: 'Hardware' };
  var td = { rows: [], unit: 'mAh', filter: 'all', src: '', since: '', total: 0 };
  var TD_HW = { cpu: 'CPU', screen: 'Screen', wifi: 'Wi-Fi', mobile_radio: 'Mobile network', bluetooth: 'Bluetooth', camera: 'Camera', audio: 'Audio',
    video: 'Video', flashlight: 'Flashlight', gnss: 'GPS (GNSS)', sensors: 'Sensors', wakelock: 'Wake locks', memory: 'Memory', phone: 'Phone calls',
    ambient_display: 'Always-on display', idle: 'Idle (device awake, nothing running)', custom: 'Other' };
  function tdHw(n) {
    var k = String(n).toLowerCase().replace(/ /g, '_');
    if (TD_HW[k]) return TD_HW[k];
    n = String(n).replace(/_/g, ' ');
    return n.charAt(0).toUpperCase() + n.slice(1);
  }
  function tdFmt(v) {
    if (td.unit === 's') {
      v = Math.round(+v);
      return v >= 3600 ? Math.floor(v / 3600) + ' h ' + Math.round(v % 3600 / 60) + ' min' : v >= 60 ? Math.round(v / 60) + ' min' : v + ' s';
    }
    return (+v).toFixed(+v >= 10 ? 1 : 2) + ' mAh';
  }
  // package of a user app row (the first one of a shared uid); '' for anything Android itself runs
  function tdPkg(r) {
    var m = r.kind === 'app' ? /^([A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)+)(?: \+\d+)?$/.exec(String(r.name)) : null, ap = (+r.uid) % 100000;
    return m && ap >= 10000 && ap <= 19999 ? m[1] : '';
  }
  function tdShow(k) {
    var f = td.filter, rows = td.rows.filter(function (r) {
      return f === 'all' || (f === 'app' && r.kind === 'app') || (f === 'system' && (r.kind === 'system' || r.kind === 'core')) || (f === 'hw' && r.kind === 'hw');
    });
    var max = rows.length ? Math.max.apply(null, rows.map(function (r) { return +r.val; })) : 1;
    var h = '<div class="tdf">' + [['all', 'All'], ['app', 'User apps'], ['system', 'System apps'], ['hw', 'Hardware']].map(function (x) {
      return '<button data-f="' + x[0] + '"' + (x[0] === f ? ' class="on"' : '') + '>' + x[1] + '</button>';
    }).join('') + '</div>';
    if (td.src === 'wake') h += '<div class="hint" style="margin-bottom:8px">This ROM has no power estimate, so the list shows how long each app held the CPU awake (wake locks), not mAh.</div>';
    h += rows.length ? rows.map(function (r, i) {
      return '<div class="tdr"><div class="t1"><span>' + (i + 1) + '. ' + esc(r.kind === 'hw' ? tdHw(r.name) : r.name) + '</span><span>' + esc(tdFmt(r.val)) + ', ' + esc(r.pct) + '%</span></div>' +
        '<div class="t2">' + esc(TD_KIND[r.kind] || r.kind) + (r.uid && r.uid !== '-' ? ', uid ' + esc(r.uid) : '') + '</div>' +
        '<i style="width:' + Math.max(2, Math.round(+r.val / max * 100)) + '%"></i>' +
        (tdPkg(r) ? '<div class="wk-blk">' + blkHtml(tdPkg(r)) + '</div>' : '') + '</div>';
    }).join('') : '<div class="hint">Nothing in this group.' + (td.src === 'power' && f !== 'hw' && !td.rows.some(function (r) { return r.kind !== 'hw'; }) ? ' Android printed no per-app rows on this ROM; send the bug report (it includes the raw dump).' : '') + '</div>';
    h += '<div class="hint">' + esc(td.since || 'Since the last charge') + '. Percent is the share of the estimated total drain; hardware rows already include the apps\u2019 part of it. Numbers come from Android\u2019s own battery stats; apps in one shared uid show as the first package +N.</div>';
    return h;
  }
  function runTop() {
    $('td-run').disabled = true;
    $('td-run').textContent = 'Reading battery stats\u2026';
    exec('sh /data/adb/modules/' + MODID + '/common/topdrain.sh 40').then(function (r) {
      if (r.errno) throw new Error((r.stderr || '').trim() || 'The command did not answer.');
      var kv = {}, rows = [], diag = [];
      r.stdout.split('\n').forEach(function (l) {
        l = l.replace(/\r$/, '');
        if (l.indexOf('R|') === 0) {
          var p = l.split('|');
          rows.push({ val: p[1], pct: p[2], kind: p[3], name: p[4], uid: p[5] });
        } else if (l.indexOf('diag=') === 0) diag.push(l.slice(5));
        else { var m = /^([a-z]+)=(.*)$/.exec(l); if (m) kv[m[1]] = m[2]; }
      });
      td.rows = rows; td.unit = kv.unit || 'mAh'; td.src = kv.src || ''; td.since = kv.since || ''; td.filter = 'all';
      if (!rows.length) {
        modal('Top battery use', '<div class="bcpop"><div class="hint" style="font-size:14px">This ROM gave no readable battery stats (source: ' + esc(kv.src || 'none') + '). ' +
          'Send the bug report from Tools so the format can be added.</div>' + (diag.length ? '<div class="hint" style="margin-top:8px">' + diag.map(esc).join('<br>') + '</div>' : '') + '</div>',
          [{ label: 'Close', primary: true }]);
        return;
      }
      modal(td.src === 'wake' ? 'Top wake lock time' : 'Top battery use', '<div class="bcpop tdpop" id="td-body">' + tdShow() + '</div>',
        [{ label: 'Refresh', fn: runTop }, { label: 'Close', primary: true }]);
      $('td-body').onclick = function (e) {
        var b = e.target.closest ? e.target.closest('button[data-f]') : null;
        if (!b) return;
        td.filter = b.getAttribute('data-f');
        $('td-body').innerHTML = tdShow();
      };
    }).catch(function (e) {
      modal('Battery stats unavailable', '<p>Couldn\'t read the battery usage list. ' + esc(e && e.message ? e.message : 'The command did not answer.') +
        '</p><p>Check that HyperCool is installed and the KernelSU manager is working, then try again.</p>',
        [{ label: 'Close' }, { label: 'Try again', primary: true, fn: runTop }]);
    }).then(function () {
      $('td-run').disabled = false;
      $('td-run').textContent = 'Show usage';
    });
  }
  $('td-run').onclick = function () {
    if (!HAS_KSU) return;
    runTop();
  };
  // Android's own battery usage counters back to zero (dumpsys batterystats --reset); HyperCool's history is a
  // separate log and stays, and the drain checks cope with a reset between two readings
  $('bs-reset').onclick = function () {
    if (!HAS_KSU) return;
    modal('Reset the usage counters?', '<p>Android forgets its battery usage numbers so far, so Top battery use starts again from zero. Battery history stays.</p>' +
      '<p>This cannot be undone.</p>', [
      { label: 'Cancel' },
      { label: 'Reset counters', primary: true, fn: function () {
        var b = $('bs-reset');
        b.disabled = true;
        exec('dumpsys batterystats --reset </dev/null 2>&1').then(function (r) {
          if (r.errno || /rror|xception|nknown|denied/.test(r.stdout || '')) throw new Error('reset failed');
          snack('Usage counters reset. Top battery use starts from zero now');
        }).catch(function () {
          snack('Couldn\'t reset the usage counters. Check that the KernelSU manager works, then try again.');
        }).then(function () { b.disabled = false; });
      } }
    ]);
  };

  /* wake sources (kernel wakeup statistics, read only; "Mark start" remembers the counters) */
  var wk = { rows: [], base: 'boot', age: 0, awake: -1, filter: 'time' };
  var NB = ' ';
  // kernel names -> what they are, most specific first; anything else is "Other (kernel)"
  var WK_GROUPS = [
    [/^PowerManagerService\.WakeLocks$/, 'Apps and Android', 'An app or Android itself held a wake lock. Top battery use shows which app.'],
    [/^PowerManager(Service)?\.(Display|SuspendLockout)/i, 'Screen', ''],
    // epoll sources carry the process name: "epolld16:system_server.[timerfd18:system_server]"
    // system_server timers are AlarmManager (app and Android alarms)
    [/^epoll\w*:system_server\b.*timerfd/i, 'Alarms and timers', 'Apps and Android wake the phone with alarms. Restrict other user apps can calm this down.'],
    [/^epoll\w*:system_server\b/i, 'Android system', 'Android itself (system_server) woke up to handle an event. Normal in small numbers.'],
    [/health@|hardware\.health|healthd/i, 'Battery and charging', 'Android checks the battery level now and then. Normal.'],
    [/fingerprint|goodix_fp|fpc|_fp_/i, 'Fingerprint', ''],
    [/qcom_rx_wakelock|ipa|rmnet|qmi|mhi|modem|smp2p|glink|ssr|diag|qrtr|cnss_ipa/i, 'Mobile data and modem', 'Often a weak signal or apps syncing over mobile data. Wi-Fi or a better signal helps.'],
    [/radio|^ril|_ril|telephony|^ims|_ims/i, 'Mobile network', 'The phone keeps talking to the network. A weak or changing signal (4G/5G) makes this go up.'],
    [/wlan|wifi|cnss|wcnss|wpa/i, 'Wi-Fi', 'Apps are using Wi-Fi in the background. Top battery use shows which app.'],
    [/xhci|dwc3|ehci|usb|typec|ucsi|pd_|_pd\b/i, 'USB and cable', 'Normal while a cable or USB device is plugged in.'],
    [/bluetooth|^bt[_-]|[_-]bt([_-]|$)|^bt$|btpower|bluedroid|^hci[0-9_]|[_-]hci([0-9_-]|$)/i, 'Bluetooth', 'A connected Bluetooth device (watch, earbuds) keeps sending data.'],
    [/vib|haptic/i, 'Vibration', ''],
    [/alarm/i, 'Alarms and timers', 'Apps wake the phone on a timer. Restrict other user apps can calm this down.'],
    // only system and vendor services can set wake-up timers of their own (apps use Android alarms)
    [/timerfd/i, 'Service timers', 'A system or vendor service woke the phone on its own timer. Normal in small numbers.'],
    [/batt|charg|chg|bms|fg_|_fg|fuel|power_supply|^qg|_qg|smb[0-9]/i, 'Battery and charging', 'Normal while charging or when a cable is plugged in.'],
    [/gps|gnss|location|^loc_|_loc_/i, 'Location', 'An app asks for your location. Check the location permission of your apps.'],
    [/sensor|ssc|sns|sensors/i, 'Sensors', ''],
    [/audio|snd|spk|wsa|aud|codec/i, 'Audio', ''],
    [/nfc/i, 'NFC', ''],
    [/cam/i, 'Camera', ''],
    [/touch|tp_|fts|goodix|input|gpio_key|pwrkey|keys/i, 'Touch and buttons', ''],
    [/eventpoll/i, 'System events', '']
  ];
  function wkGroup(n) {
    for (var i = 0; i < WK_GROUPS.length; i++) if (WK_GROUPS[i][0].test(n)) return WK_GROUPS[i];
    return [null, 'Other (kernel)', ''];
  }
  function fmtMs(v) {
    v = +v;
    if (v >= 3600000) return Math.floor(v / 3600000) + NB + 'h ' + Math.round(v % 3600000 / 60000) + NB + 'min';
    if (v >= 60000) return Math.round(v / 60000) + NB + 'min';
    if (v >= 1000) return (v / 1000).toFixed(1) + NB + 's';
    return Math.round(v) + NB + 'ms';
  }
  function fmtAge(s) {
    s = +s;
    return s >= 3600 ? Math.floor(s / 3600) + NB + 'h ' + Math.round(s % 3600 / 60) + NB + 'min' : s >= 60 ? Math.round(s / 60) + NB + 'min' : s + NB + 's';
  }
  // one line on top: how much of the time the phone was awake (only after Mark start, where the screen was meant to be off)
  function wkSummary() {
    if (wk.base !== 'mark') {
      return '<div class="wk-sum"><b>Totals since the phone started</b> (up ' + esc(fmtAge(wk.age)) + '), screen-on time included. For a fair reading:' +
        '<ol class="wk-steps"><li>Press <b>Mark start</b></li><li>Lock the phone for 30 minutes</li><li>Open this again</li></ol></div>';
    }
    var h = '<div class="wk-sum">Counted since you pressed Mark start, ' + esc(fmtAge(wk.age)) + ' ago.';
    if (wk.awake >= 0 && wk.age >= 60) {
      var pct = Math.min(100, wk.awake / 10 / wk.age), cls = pct > 25 ? 'bad' : pct > 10 ? 'warn' : 'ok';
      var verdict = pct > 25 ? 'That is high.' : pct > 10 ? 'That is a bit high.' : 'That is normal.';
      h += ' <span class="wk-v ' + cls + '">The phone was awake ' + (pct >= 10 ? Math.round(pct) : pct.toFixed(1)) + '% of the time. ' + verdict + '</span>' +
        ' <span class="wk-n">(If the screen was on in between, a high number is expected.)</span>';
    }
    return h + '</div>';
  }
  function wkShow() {
    var byTime = wk.filter === 'time', rows = wk.rows.slice().sort(function (a, b) {
      return byTime ? b.ms - a.ms : b.wake - a.wake;
    }).filter(function (r) { return byTime ? r.ms > 0 : r.wake > 0; }).slice(0, 25);
    var max = rows.length ? (byTime ? rows[0].ms : rows[0].wake) : 1;
    var h = '<div class="tdf">' + [['time', 'Awake time'], ['wake', 'Wake-ups']].map(function (x) {
      return '<button data-f="' + x[0] + '"' + (x[0] === wk.filter ? ' class="on"' : '') + '>' + x[1] + '</button>';
    }).join('') + '</div>' + wkSummary();
    var tipped = {};
    h += rows.length ? rows.map(function (r, i) {
      var g = wkGroup(r.name), val = byTime ? fmtMs(r.ms) : r.wake + (r.wake === 1 ? ' wake-up' : ' wake-ups');
      // high: kept the phone awake for 10% or more of the counted time (only after Mark start)
      var hi = wk.base === 'mark' && wk.age >= 60 && r.ms >= wk.age * 100;
      var sub = byTime ? r.wake + (r.wake === 1 ? ' wake-up' : ' wake-ups') + (r.prev > 0 ? ', blocked sleep ' + fmtMs(r.prev) : '')
        : 'Awake ' + fmtMs(r.ms);
      var tip = hi && g[2] && !tipped[g[1]] ? (tipped[g[1]] = 1, g[2]) : '';
      var apps = r.name === 'PowerManagerService.WakeLocks';
      return '<div class="tdr' + (hi ? ' hi' : '') + (apps ? ' wk-apps" data-apps="1" role="button" tabindex="0' : '') + '"><div class="t1"><span>' + (i + 1) + '. ' + esc(g[1]) + '</span><span>' + esc(val) + '</span></div>' +
        '<div class="t2">' + esc(r.name) + ' &middot; ' + esc(sub) + '</div>' +
        (apps ? '<div class="wk-link">Show which apps &rsaquo;</div>' : '') +
        (tip ? '<div class="t3">' + esc(tip) + '</div>' : '') +
        '<i style="width:' + Math.max(2, Math.round((byTime ? r.ms : r.wake) / max * 100)) + '%"></i></div>';
    }).join('') : '<div class="hint">Nothing counted' + (wk.base === 'mark' ? ' since the mark.' : ' yet.') + '</div>';
    h += '<div class="hint">Awake time: how long a source kept the CPU from sleeping. Wake-ups: how often it stopped or ended deep sleep. ' +
      'The small grey text is the kernel name.</div>';
    return h;
  }
  function runWake() {
    $('wk-run').disabled = true;
    $('wk-run').textContent = 'Reading…';
    exec('sh /data/adb/modules/' + MODID + '/common/wakeups.sh').then(function (r) {
      if (r.errno) throw new Error((r.stderr || '').trim() || 'The command did not answer.');
      var kv = {}, rows = [];
      r.stdout.split('\n').forEach(function (l) {
        l = l.replace(/\r$/, '');
        if (l.indexOf('W|') === 0) {
          var p = l.split('|');
          rows.push({ name: p[1], ms: +p[2] || 0, act: +p[3] || 0, wake: +p[4] || 0, prev: +p[5] || 0 });
        } else { var m = /^([a-z]+)=(.*)$/.exec(l); if (m) kv[m[1]] = m[2]; }
      });
      if (kv.src !== 'wakeup') {
        modal('Wake sources', '<div class="bcpop"><div class="hint" style="font-size:14px">This kernel does not list wakeup sources (no /sys/class/wakeup).</div></div>',
          [{ label: 'Close', primary: true }]);
        return;
      }
      wk.rows = rows; wk.base = kv.base === 'mark' ? 'mark' : 'boot'; wk.age = +kv.age || 0; wk.filter = 'time';
      wk.awake = /^[0-9]+$/.test(kv.awake || '') ? +kv.awake : -1;
      modal('Wake sources', '<div class="bcpop tdpop" id="wk-body">' + wkShow() + '</div>', [
        { label: 'Close' },
        { label: wk.base === 'mark' ? 'Start over' : 'Mark start', fn: function () {
          // reading the app stats takes a few seconds: show it on the button and block a second tap
          $('wk-run').disabled = true;
          $('wk-run').textContent = 'Marking…';
          snack('Marking the start, this takes a few seconds…');
          exec('sh /data/adb/modules/' + MODID + '/common/wakeups.sh mark').then(function (m) {
            if (m.errno) throw new Error('mark');
            snack('Counting from now'); runWake();
          })
            .catch(function () {
              snack('Couldn\'t save the mark. Check free space, then try again.');
              $('wk-run').disabled = false;
              $('wk-run').textContent = 'Show sources';
            });
        } },
        { label: 'Refresh', primary: true, fn: runWake }
      ]);
      $('wk-body').onkeydown = function (e) {
        if ((e.key === 'Enter' || e.key === ' ') && e.target.closest && e.target.closest('[data-apps]')) { e.preventDefault(); runWakeApps(); }
      };
      $('wk-body').onclick = function (e) {
        if (e.target.closest && e.target.closest('[data-apps]')) { runWakeApps(); return; }
        var b = e.target.closest ? e.target.closest('button[data-f]') : null;
        if (!b) return;
        wk.filter = b.getAttribute('data-f');
        $('wk-body').innerHTML = wkShow();
      };
    }).catch(function (e) {
      modal('Wake sources unavailable', '<p>Couldn\'t read the wakeup statistics. ' + esc(e && e.message ? e.message : 'The command did not answer.') +
        '</p><p>Check that HyperCool is installed and the KernelSU manager is working, then try again.</p>',
        [{ label: 'Close' }, { label: 'Try again', primary: true, fn: runWake }]);
    }).then(function () {
      $('wk-run').disabled = false;
      $('wk-run').textContent = 'Show sources';
    });
  }
  /* what "Apps and Android" is made of: partial wake locks per app from Android's battery stats */
  var UID_NAMES = { 0: 'Kernel and root', 1000: 'Android system', 1001: 'Phone and mobile network', 1002: 'Bluetooth', 1010: 'Wi-Fi',
    1013: 'Media', 1041: 'Audio', 1047: 'Camera', 1021: 'Location (GPS)', 1027: 'NFC', 1073: 'Network stack' };
  function wlTag(t) {
    var m;
    // "*job*/", and since Android 14 "*job*r/" (regular), "*job*e/" (expedited), "*job*u/" (user-initiated)
    if ((m = /^\*job\*[a-z]?\/[^\/]+\/(.+)$/.exec(t))) return 'Background job ' + m[1].replace(/^.*\./, '');
    if (/^\*sync\*/.test(t)) return 'Account sync';
    if (/^\*alarm\*/.test(t)) return 'Alarms';
    if (/^\*launch\*/.test(t)) return 'App start';
    if (/^\*gms_scheduler\*|GCM|fcm|Gcm/.test(t)) return 'Push messages';
    if (/^Nlp|NetworkLocation|UlrDispatcher/i.test(t)) return 'Network location';
    if (/^RILJ|RIL_|Telephony/.test(t)) return 'Mobile network';
    if (/AudioMix|AudioIn|AudioDup/.test(t)) return 'Playing or recording audio';
    if (/WifiSuspend|WifiStateMachine|wifi/i.test(t)) return 'Wi-Fi';
    return t.length > 40 ? t.slice(0, 38) + '\u2026' : t;
  }
  function wlApp(uid, pkg) {
    if (UID_NAMES.hasOwnProperty(uid)) return UID_NAMES[uid];
    if (pkg && pkg !== '-') { var n = cpuName(pkg, uid)[0]; return /^App: /.test(n) ? pkg : n; }
    return 'uid ' + uid;
  }
  function runWakeApps() {
    exec('sh /data/adb/modules/' + MODID + '/common/wakeups.sh apps').then(function (r) {
      if (r.errno) throw new Error((r.stderr || '').trim() || 'The command did not answer.');
      var kv = {}, by = {};
      r.stdout.split('\n').forEach(function (l) {
        l = l.replace(/\r$/, '');
        if (l.indexOf('A|') === 0) {
          var p = l.split('|'), uid = p[1], ms = +p[p.length - 2] || 0, n = +p[p.length - 1] || 0, tag = p.slice(3, p.length - 2).join('|');
          var a = by[uid] = by[uid] || { uid: uid, pkg: p[2], ms: 0, n: 0, tags: [] };
          a.ms += ms; a.n += n; a.tags.push({ t: tag, ms: ms, n: n });
        } else { var m = /^([a-z]+)=(.*)$/.exec(l); if (m) kv[m[1]] = m[2]; }
      });
      if (kv.src !== 'bstats') {
        modal('Apps holding wake locks', '<div class="bcpop"><div class="hint" style="font-size:14px">Android\'s battery stats did not answer, so the apps behind this cannot be listed.</div></div>',
          [{ label: 'Back', fn: runWake }, { label: 'Close', primary: true }]);
        return;
      }
      var list = Object.keys(by).map(function (k) { return by[k]; }).sort(function (a, b) { return b.ms - a.ms; }).slice(0, 20);
      var max = list.length ? list[0].ms : 1;
      var head = kv.base === 'mark' ? 'Since you pressed Mark start, ' + fmtAge(kv.age) + ' ago.'
        : kv.reset === '1' ? 'Android reset its battery stats after a full charge since your mark, so this counts from that reset.'
        : 'Since the last full charge (Android battery stats). For a fair reading press Mark start first.';
      var h = '<div class="bcpop tdpop"><div class="wk-sum">' + esc(head) + '</div>' +
        (list.length ? list.map(function (a, i) {
          var tags = a.tags.sort(function (x, y) { return y.ms - x.ms; }).slice(0, 3).map(function (t) {
            return esc(wlTag(t.t)) + ' ' + fmtMs(t.ms);
          }).join(', ');
          var who = wlApp(a.uid, a.pkg), sub = (a.pkg !== '-' && who !== a.pkg ? esc(a.pkg) + ' &middot; ' : '') + a.n + (a.n === 1 ? ' time' : ' times');
          // user apps only (uid 10000-19999 in any user): Android itself cannot be blocked
          var ap = (+a.uid) % 100000, blk = a.pkg !== '-' && ap >= 10000 && ap <= 19999 && /^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$/.test(a.pkg);
          return '<div class="tdr"><div class="t1"><span>' + (i + 1) + '. ' + esc(who) + '</span><span>' + fmtMs(a.ms) + '</span></div>' +
            '<div class="t2">' + sub + '</div><div class="t2">' + tags + '</div>' +
            '<i style="width:' + Math.max(2, Math.round(a.ms / max * 100)) + '%"></i>' +
            (blk ? '<div class="wk-blk">' + blkHtml(a.pkg) + '</div>' : '') + '</div>';
        }).join('') : '<div class="hint">No app held a wake lock' + (kv.base === 'mark' ? ' since the mark.' : ' yet.') + '</div>') +
        '<div class="hint">Time an app kept the CPU awake with a wake lock, screen-on time included. When several apps hold one at once, Android splits the time between them.</div></div>';
      modal('Apps holding wake locks', h, [{ label: 'Back', fn: runWake }, { label: 'Close', primary: true }]);
    }).catch(function (e) {
      modal('Apps unavailable', '<p>Couldn\'t read the battery stats. ' + esc(e && e.message ? e.message : 'The command did not answer.') + '</p>',
        [{ label: 'Back', fn: runWake }, { label: 'Close', primary: true }]);
    });
  }
  $('wk-run').onclick = function () {
    if (!HAS_KSU) return;
    runWake();
  };

  /* CPU use now (two samples of /proc/<pid>/stat a few seconds apart, read only) */
  // process names -> what they are; app packages keep their package name
  var CPU_NAMES = [
    [/^system_server$/, 'Android system'],
    [/surfaceflinger$/, 'Screen drawing'],
    [/^com\.android\.systemui$/, 'Status bar and notifications'],
    [/^com\.(miui\.home|mi\.android\.globallauncher|android\.launcher3?)$/, 'Home screen'],
    [/^com\.google\.android\.gms(\.persistent|\.unstable|:.*)?$/, 'Google Play services'],
    [/^com\.android\.vending/, 'Play Store'],
    [/^com\.android\.phone$/, 'Phone and mobile network'],
    [/webview.*sandboxed_process|sandboxed_process.*webview/i, 'Web pages inside apps'],
    [/^(media\.codec|media\.swcodec|mediaserver|media\.extractor)/, 'Video and media'],
    [/^(audioserver|android\.hardware\.audio)/, 'Audio'],
    [/^cameraserver|android\.hardware\.camera/, 'Camera'],
    [/^(kswapd|kcompactd)/, 'Memory cleanup (kernel)'],
    [/^lmkd$/, 'Memory manager'],
    [/^(irq\/|ksoftirqd)/, 'Hardware interrupts (kernel)'],
    [/^(kworker|rcu|migration|cpuhp|watchdog|kthreadd|ksmd|writeback|jbd2|f2fs|dm[-_]|loop|mmc|scsi|ufs|binder|crtc|kgsl|mdss|msm|qcom|sugov|walt|cfinteractive)/i, 'Kernel work'],
    [/^logd$/, 'System log'],
    [/^init$/, 'Android init'],
    [/^(android\.hardware|vendor\.)/, 'Hardware service'],
    [/thermal|thermald|mi_thermald/i, 'Thermal control'],
    [/^\/?(system|vendor|apex)\//, null]
  ];
  // the root manager (and its web view) runs this window: left out of the list
  var CPU_SELF = /kernelsu|ksunext|resukisu|sukisu|apatch|magisk/i;
  function cpuName(name, uid) {
    var base = name.replace(/^.*\//, '');
    for (var i = 0; i < CPU_NAMES.length; i++) {
      if (CPU_NAMES[i][0].test(name) || CPU_NAMES[i][0].test(base)) return CPU_NAMES[i][1] ? [CPU_NAMES[i][1], name] : [base, name];
    }
    if (+uid >= 10000 && /\./.test(name)) return ['App: ' + name.replace(/:.*$/, ''), name];
    return [base, name];
  }
  // measuring window in seconds (cpunow.sh accepts 2 to 10); the button counts it down
  var CN_WIN = 2;
  function runCpuNow() {
    var btn = $('cn-run'), left = CN_WIN;
    btn.disabled = true;
    btn.textContent = 'Measuring… ' + left + NB + 's';
    var tick = setInterval(function () {
      left--;
      btn.textContent = left > 0 ? 'Measuring… ' + left + NB + 's' : 'Reading…';
    }, 1000);
    exec('sh /data/adb/modules/' + MODID + '/common/cpunow.sh ' + CN_WIN).then(function (r) {
      if (r.errno) throw new Error((r.stderr || '').trim() || 'The command did not answer.');
      var kv = {}, rows = [];
      r.stdout.split('\n').forEach(function (l) {
        l = l.replace(/\r$/, '');
        if (l.indexOf('R|') === 0) {
          var p = l.split('|');
          rows.push({ pct: +p[1] || 0, pid: p[2], uid: p[3], name: p.slice(4).join('|') });
        } else { var m = /^([a-z]+)=(.*)$/.exec(l); if (m) kv[m[1]] = m[2]; }
      });
      rows = rows.filter(function (x) { return !CPU_SELF.test(x.name); });
      // percent of the whole CPU (all cores together = 100%)
      var nc = Math.max(1, +kv.ncpu || 8);
      rows.forEach(function (x) { x.tot = x.pct / nc; });
      var sum = rows.reduce(function (a, x) { return a + x.tot; }, 0), top = rows[0];
      var cls = sum > 30 ? 'bad' : sum > 10 ? 'warn' : 'ok', sumTxt;
      if (!rows.length || sum < 10) sumTxt = 'The phone is quiet: ' + (sum < 1 ? 'under 1' : Math.round(sum)) + '% of the CPU is in use.';
      else sumTxt = (sum > 30 ? 'The phone is busy: ' : 'The phone is a bit busy: ') + Math.round(sum) + '% of the CPU is in use' +
        (top && top.tot >= 5 ? ', most of it by ' + cpuName(top.name, top.uid)[0] + '.' : '.');
      var max = rows.length ? rows[0].tot : 1;
      var fmt = function (v) { return v >= 10 ? Math.round(v) + '%' : v >= 0.1 ? v.toFixed(1) + '%' : '<0.1%'; };
      var h = '<div class="bcpop tdpop"><div class="wk-sum"><span class="wk-v ' + cls + '">' + esc(sumTxt) + '</span>' +
        ' <span class="wk-n">Measured for ' + esc(kv.win || String(CN_WIN)) + NB + 's. 100% means all ' + nc + ' cores fully busy.</span></div>' +
        (rows.length ? rows.map(function (x, i) {
          var nm = cpuName(x.name, x.uid), u = +x.uid, kind = x.uid === '-' ? 'Process' : u >= 10000 ? 'App' : 'System';
          var core = x.pct >= 95 ? 'about ' + Math.round(x.pct / 100) + (Math.round(x.pct / 100) === 1 ? ' full core' : ' full cores') : Math.round(x.pct) + '% of one core';
          return '<div class="tdr' + (x.tot >= 10 ? ' hi' : '') + '"><div class="t1"><span>' + (i + 1) + '. ' + esc(nm[0]) + '</span><span>' + fmt(x.tot) + '</span></div>' +
            '<div class="t2">' + (nm[1] !== nm[0] ? esc(nm[1].length > 48 ? nm[1].slice(0, 46) + '\u2026' : nm[1]) + ' &middot; ' : '') + kind + ', ' + esc(core) + ', pid ' + esc(x.pid) + '</div>' +
            '<i style="width:' + Math.max(2, Math.round(x.tot / max * 100)) + '%"></i></div>';
        }).join('') : '<div class="hint">Nothing else used the CPU in this time.</div>') +
        '<div class="hint">This measurement and the root manager window are left out. Nothing is changed.</div></div>';
      modal('CPU use now', h, [{ label: 'Close' }, { label: 'Measure again', primary: true, fn: runCpuNow }]);
    }).catch(function (e) {
      modal('CPU use unavailable', '<p>Couldn\'t measure the CPU use. ' + esc(e && e.message ? e.message : 'The command did not answer.') +
        '</p><p>Check that HyperCool is installed and the KernelSU manager is working, then try again.</p>',
        [{ label: 'Close' }, { label: 'Try again', primary: true, fn: runCpuNow }]);
    }).then(function () {
      clearInterval(tick);
      btn.disabled = false;
      btn.textContent = 'Measure';
    });
  }
  $('cn-run').onclick = function () {
    if (!HAS_KSU) return;
    runCpuNow();
  };

  /* what's new: once after each module update (remembered in this browser only) */
  var NEWS = HC.NEWS;
  function whatsNew(ver) {
    var v = String(ver).replace(/^v/i, '').trim(), seen = null;
    try { seen = localStorage.getItem('hc_seen_ver'); } catch (e) { seen = null; }
    if (!NEWS[v]) return;
    // the version and the number of entries: entries added to the same version show once more
    var key = v + '#' + NEWS[v].length;
    if (seen === key) return;
    var tries = 0;
    (function show() {
      // another dialog is open: look again a little later (at most a minute)
      if ($('modal').classList.contains('show')) { if (++tries < 20) setTimeout(show, 3000); return; }
      try { localStorage.setItem('hc_seen_ver', key); } catch (e) { /* no storage: it may show again next time */ }
      modal('What\'s new in v' + v, NEWS[v].map(function (x) { return '<p><b>' + esc(x[0]) + '</b><br>' + esc(x[1]) + '</p>'; }).join(''),
        [{ label: 'Got it', primary: true }]);
    })();
  }


  /* hibernate apps now: the same rules as the screen-off hibernation */
  function hbMode() { return String(cfg.hibernate_mode || 'stop') === 'kill' ? 'kill' : 'stop'; }
  function runHibernate() {
    var btn = $('hb-run'), kill = hbMode() === 'kill';
    btn.disabled = true; btn.textContent = 'Working…';
    exec('sh /data/adb/modules/' + MODID + '/common/hibernate.sh ' + hbMode() + ' now').then(function (r) {
      var line = String(r.stdout || '').split('\n').filter(function (l) { return /^R\|/.test(l); }).pop() || '';
      var f = line.split('|');
      if (f[1] === 'busy') { snack('Hibernation is already running'); return; }
      if (f[1] === 'noalarm') {
        modal('Nothing was stopped', '<p>The alarm list of this ROM could not be read, so HyperCool cannot tell which app has an alarm set. ' +
          'No app was stopped, so no alarm gets lost.</p>', [{ label: 'Close' }]);
        return;
      }
      if (f.length < 8) throw new Error('No answer from hibernate.sh.');
      var pk = f[7] ? f[7].split(',').filter(Boolean) : [], lb = {};
      try { lb = pk.length ? nativeLabels(pk) : {}; } catch (x) { lb = {}; }
      var sk = [];
      if (+f[2]) sk.push(f[2] + ' protected or default');
      if (+f[3]) sk.push(f[3] + ' in use');
      if (+f[4]) sk.push(f[4] + ' with an alarm');
      if (+f[5]) sk.push(f[5] + ' with an unknown state');
      var h = '<p><b>' + pk.length + '</b> ' + (pk.length === 1 ? 'app' : 'apps') + (kill ? ' closed in the background.' : ' stopped until you open them.') + '</p>' +
        (pk.length ? '<p>' + pk.map(function (p) { return esc(lb[p] || p); }).join(', ') + '</p>' : '<p>Nothing else was running in the background.</p>') +
        (sk.length ? '<p class="wk-n">Left alone: ' + esc(sk.map(HC.t).join(', ')) + '.</p>' : '') +
        (+f[6] ? '<p class="wk-n">' + esc(f[6]) + ' could not be stopped.</p>' : '');
      modal('Hibernate apps now', h, [{ label: 'Close' }]);
      try { loadKeepers(true); } catch (x) { }
    }).catch(function (e) {
      modal('Hibernation unavailable', '<p>' + esc(e && e.message ? e.message : 'The command did not answer.') +
        '</p><p>Check that HyperCool is installed and the KernelSU manager is working, then try again.</p>', [{ label: 'Close' }]);
    }).then(function () {
      btn.disabled = false; btn.textContent = 'Hibernate';
    });
  }
  $('hb-run').onclick = function () {
    if (!HAS_KSU) return;
    var kill = hbMode() === 'kill', btn = $('hb-run');
    btn.disabled = true; btn.textContent = 'Checking…';
    // preview: the same checks as a real run, nothing is stopped
    exec('sh /data/adb/modules/' + MODID + '/common/hibernate.sh ' + hbMode() + ' preview').then(function (r) {
      var line = String(r.stdout || '').split('\n').filter(function (l) { return /^R\|/.test(l); }).pop() || '';
      var f = line.split('|');
      if (f[1] === 'busy') { snack('Hibernation is already running'); return; }
      if (f[1] === 'noalarm') {
        modal('Nothing can be stopped', '<p>The alarm list of this ROM could not be read, so HyperCool cannot tell which app has an alarm set. ' +
          'No app is stopped, so no alarm gets lost.</p>', [{ label: 'Close' }]);
        return;
      }
      if (f.length < 8) throw new Error('No answer from hibernate.sh.');
      var pk = f[7] ? f[7].split(',').filter(Boolean) : [], lb = {};
      try { lb = pk.length ? nativeLabels(pk) : {}; } catch (x) { lb = {}; }
      var sk = [];
      if (+f[2]) sk.push(f[2] + ' protected or default');
      if (+f[3]) sk.push(f[3] + ' in use');
      if (+f[4]) sk.push(f[4] + ' with an alarm');
      var left = (sk.length ? '<p class="wk-n">Left alone: ' + esc(sk.map(HC.t).join(', ')) + '.</p>' : '');
      if (!pk.length) {
        modal('Nothing to hibernate', '<p>No app is running in the background right now, apart from the ones that are always left alone.</p>' + left, [{ label: 'Close' }]);
        return;
      }
      modal('Hibernate ' + pk.length + (pk.length === 1 ? ' app?' : ' apps?'),
        '<p>' + pk.map(function (p) { return '<b>' + esc(lb[p] || p) + '</b>'; }).join(', ') + '</p>' +
        '<p>' + (kill ? 'Their background processes are closed. Their notifications still arrive.' :
          'They stay asleep until you open them: no notifications, reminders or syncs from them until then.') + '</p>' + left +
        '<p class="wk-n">Put an app in Protected apps to keep it out of this list. The list is checked again when you press Hibernate.</p>',
        [{ label: 'Cancel' }, { label: 'Hibernate', primary: true, fn: runHibernate }]);
    }).catch(function (e) {
      modal('Hibernation unavailable', '<p>' + esc(e && e.message ? e.message : 'The command did not answer.') +
        '</p><p>Check that HyperCool is installed and the KernelSU manager is working, then try again.</p>', [{ label: 'Close' }]);
    }).then(function () {
      btn.disabled = false; btn.textContent = 'Hibernate';
    });
  };

  /* battery history: bat_hist.csv of the battery keeper (time,level,temp,charger,screen,paused) */
  var bhRows = [], bhSpan = 24; var bhHeat = null;
  function bhParse(txt) {
    var out = [];
    String(txt || '').split('\n').forEach(function (l) {
      var a = l.trim().split(',');
      if (a.length < 6 || !/^\d{9,}$/.test(a[0]) || !/^\d+$/.test(a[1])) return;
      out.push({ t: +a[0], l: +a[1], c: /^-?\d+$/.test(a[2]) ? +a[2] / 10 : null, p: a[3] === '1', s: a[4] === '1', z: a[5] === '1' });
    });
    return out.sort(function (x, y) { return x.t - y.t; });
  }
  function bhDur(h) { return h < 1 ? Math.round(h * 60) + ' min' : (Math.round(h * 10) / 10) + ' h'; }
  // drain per hour between two points without a charger, by the screen state at the first point.
  // A gap of deep sleep counts for the state before it; a level that rose without a charger is the gauge
  function bhStats(r) {
    var on = { d: 0, h: 0 }, off = { d: 0, h: 0 }, gain = 0, tmin = null, tmax = null;
    for (var i = 1; i < r.length; i++) {
      var a = r[i - 1], b = r[i], h = (b.t - a.t) / 3600;
      if (h <= 0 || h > 24) continue;
      if (a.p || b.p) { if (b.l > a.l) gain += b.l - a.l; continue; }
      if (b.l > a.l) continue;
      var x = a.s ? on : off;
      x.d += a.l - b.l; x.h += h;
    }
    r.forEach(function (e) {
      if (e.c == null) return;
      if (tmin == null || e.c < tmin) tmin = e.c;
      if (tmax == null || e.c > tmax) tmax = e.c;
    });
    return { on: on, off: off, gain: gain, tmin: tmin, tmax: tmax };
  }
  function bhRate(x) { return x.h >= 0.5 ? (x.d / x.h).toFixed(1) + '%/h over ' + bhDur(x.h) : 'not enough data yet'; }
  function bhHm(t) { var d = new Date(t * 1000); return ('0' + d.getHours()).slice(-2) + ':' + ('0' + d.getMinutes()).slice(-2); }
  function bhChart(r, t0, t1) {
    var W = 320, H = 150, L = 30, R = 26, T = 8, B = 18, w = W - L - R, h = H - T - B, i, a, b;
    var lo = 25, hi = 45;
    r.forEach(function (e) { if (e.c != null) { lo = Math.min(lo, Math.floor(e.c / 5) * 5); hi = Math.max(hi, Math.ceil(e.c / 5) * 5); } });
    function X(t) { return (L + (t - t0) / (t1 - t0) * w).toFixed(1); }
    function Y(v) { return (T + h - v / 100 * h).toFixed(1); }
    function TY(c) { return (T + h - (c - lo) / (hi - lo) * h).toFixed(1); }
    var g = '';
    [0, 50, 100].forEach(function (v) {
      g += '<line x1="' + L + '" x2="' + (L + w) + '" y1="' + Y(v) + '" y2="' + Y(v) + '" stroke="var(--line)" stroke-width="1"/>' +
        '<text x="' + (L - 4) + '" y="' + (+Y(v) + 3) + '" text-anchor="end">' + v + '%</text>';
    });
    g += '<text x="' + (L + w + 4) + '" y="' + (T + 3) + '">' + hi + '°</text><text x="' + (L + w + 4) + '" y="' + (T + h + 3) + '">' + lo + '°</text>';
    [t0, (t0 + t1) / 2, t1].forEach(function (t, k) {
      g += '<text x="' + X(t) + '" y="' + (H - 4) + '" text-anchor="' + (k === 0 ? 'start' : k === 2 ? 'end' : 'middle') + '">' + bhHm(t) + '</text>';
    });
    var bands = '', strip = '';
    for (i = 1; i < r.length; i++) {
      a = r[i - 1]; b = r[i];
      var x1 = +X(Math.max(a.t, t0)), x2 = +X(b.t), bw = Math.max(0.5, x2 - x1).toFixed(1);
      if (a.p) bands += '<rect x="' + x1.toFixed(1) + '" y="' + T + '" width="' + bw + '" height="' + h + '" fill="var(--ok)" opacity="' + (a.z ? '.10' : '.18') + '"/>';
      if (a.s) strip += '<rect x="' + x1.toFixed(1) + '" y="' + (T + h - 3) + '" width="' + bw + '" height="3" fill="var(--pri)" opacity=".55"/>';
    }
    var lv = '', tp = '', pen = 'M';
    r.forEach(function (e) {
      lv += (lv ? 'L' : 'M') + X(e.t) + ' ' + Y(e.l);
      if (e.c == null) { pen = 'M'; return; }
      tp += pen + X(e.t) + ' ' + TY(e.c); pen = 'L';
    });
    return '<svg class="bh-svg" viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="Battery level and temperature">' + g + bands + strip +
      (tp ? '<path d="' + tp + '" fill="none" stroke="var(--hot)" stroke-width="1.4" stroke-dasharray="3 2"/>' : '') +
      '<path d="' + lv + '" fill="none" stroke="var(--pri)" stroke-width="2" stroke-linejoin="round"/></svg>';
  }
  function bhBody() {
    var now = Math.floor(Date.now() / 1000), last = bhRows.length ? bhRows[bhRows.length - 1].t : now;
    var t1 = Math.max(now, last), t0 = t1 - bhSpan * 3600;
    // the point just before the window starts the line at its left edge
    var r = [], prev = null;
    bhRows.forEach(function (e) { if (e.t < t0) prev = e; else r.push(e); });
    // the point before the window, moved to its left edge (level and state as they were then)
    if (prev) r.unshift({ t: t0, l: prev.l, c: prev.c, p: prev.p, s: prev.s, z: prev.z });
    var real = r.length - (prev ? 1 : 0), st = bhStats(r), seg = [[12, '12 h'], [24, '24 h'], [48, '48 h']];
    // the temperature of the point before the window is not in it
    if (prev) { var rt = bhStats(r.slice(1)); st.tmin = rt.tmin; st.tmax = rt.tmax; }
    return '<div class="apseg bh-seg">' + seg.map(function (x) {
        return '<button data-h="' + x[0] + '" aria-pressed="' + (x[0] === bhSpan) + '"' + (x[0] === bhSpan ? ' class="on"' : '') + '>' + x[1] + '</button>';
      }).join('') + '</div>' +
      (real < 1 ? '<p class="desc">No points in this period. Pick a longer one.</p>' : r.length > 1 ? bhChart(r, t0, t1) : '<p class="desc">Not enough points in this period yet.</p>') +
      '<div class="bh-leg"><span><i style="background:var(--pri)"></i>Level</span><span><i style="background:var(--hot)"></i>Temperature</span>' +
      '<span><i style="background:var(--ok);opacity:.5"></i>Charger</span><span><i style="background:var(--pri);opacity:.55"></i>Screen on</span></div>' +
      '<div class="bcpop"><table>' +
      '<tr><td>Drain, screen on</td><td>' + esc(bhRate(st.on)) + '</td></tr>' +
      '<tr><td>Drain, screen off</td><td>' + esc(bhRate(st.off)) + '</td></tr>' +
      '<tr><td>Charged</td><td>' + (st.gain ? '+' + st.gain + '%' : 'not on the charger') + '</td></tr>' +
      '<tr><td>Temperature</td><td>' + (st.tmin == null ? 'not readable' : st.tmin.toFixed(1) + ' – ' + st.tmax.toFixed(1) + ' °C') + '</td></tr>' +
      '<tr><td>Points</td><td>' + real + '</td></tr>' +
      (bhHeat && bhHeat.c > 0 ? '<tr><td>At 40 °C or more</td><td>' + esc(bhDur(bhHeat.a / 3600)) + ' in ' + bhHeat.d + ' day' + (bhHeat.d > 1 ? 's' : '') + '</td></tr>' +
        '<tr><td>At 45 °C or more</td><td>' + esc(bhDur(bhHeat.b / 3600)) + '</td></tr>' : '') + '</table>' +
      '<div class="hint">A point every 5 minutes while the phone is awake. Deep sleep leaves gaps; the line joins them and the drop counts for the screen state before the gap.' +
      (bhHeat && bhHeat.c > 0 ? ' Hours at 40 / 45 °C are for the last 7 days of awake time: heat is what wears a battery most.' : '') + '</div></div>';
  }
  function bhBind() {
    $('m-body').querySelectorAll('.bh-seg button').forEach(function (b) {
      b.onclick = function () { bhSpan = +b.getAttribute('data-h'); $('m-body').innerHTML = bhBody(); bhBind(); };
    });
  }
  function bhExport() {
    exec('f=/sdcard/Download/HyperCool_battery_history.csv; { echo "time,level,temp_0.1C,charger,screen_on,charging_paused"; cat ' + DATA + '/bat_hist.csv; } > "$f" && echo "OK $f"').then(function (r) {
      var m = /OK (\S+)/.exec(r.stdout || '');
      snack(m ? 'Saved to Download/HyperCool_battery_history.csv' : 'Could not save the file');
    });
  }
  $('bh-run').onclick = function () {
    if (!HAS_KSU) return;
    var btn = this;
    btn.disabled = true;
    exec('cat ' + DATA + '/bat_hist.csv 2>/dev/null; echo "#HEAT"; cat ' + DATA + '/heat.days 2>/dev/null').then(function (r) {
      var parts = String(r.stdout || '').split('#HEAT');
      bhRows = bhParse(parts[0]);
      // heat.days: <date> <seconds read> <seconds at 40 C+> <seconds at 45 C+>, the last 7 days count
      bhHeat = { c: 0, a: 0, b: 0, d: 0 };
      var days = (parts[1] || '').split('\n').filter(function (l) { return /^\d{4}-\d\d-\d\d \d+ \d+ \d+$/.test(l.trim()); }).slice(-7);
      days.forEach(function (l) { var x = l.trim().split(' '); bhHeat.c += +x[1]; bhHeat.a += +x[2]; bhHeat.b += +x[3]; bhHeat.d++; });
      if (bhRows.length < 2) {
        var off = String(saved.bat_hist) !== '1';
        modal('Battery history', off ?
          '<p>Battery history is off. Turn on <b>Battery history</b> in Battery drain (kernel), save and reboot. The chart fills in from then on.</p>' :
          '<p>No points yet. The first ones are saved a few minutes after boot, then every 5 minutes while the phone is awake.</p>',
          [{ label: 'Close' }]);
        return;
      }
      modal('Battery history', bhBody(), [{ label: 'Export', fn: bhExport }, { label: 'Close', primary: true }]);
      bhBind();
    }).then(function () { btn.disabled = false; });
  };

  /* leftover app folders (Android/data, Android/obb of apps that are gone) */
  function loSize(kb) { kb = +kb || 0; return kb >= 1048576 ? (kb / 1048576).toFixed(1) + ' GB' : kb >= 1024 ? (kb / 1024).toFixed(1) + ' MB' : kb + ' KB'; }
  function loClean() {
    snack('Deleting leftover folders…');
    exec('sh /data/adb/modules/' + MODID + '/common/leftover.sh clean').then(function (r) {
      var f = (String(r.stdout || '').split('\n').filter(function (l) { return /^R\|/.test(l); }).pop() || '').split('|');
      if (f[1] === 'nopkgs') { snack('Installed apps could not be read, nothing was deleted'); return; }
      if (f.length < 4) { snack('Leftover clean did not answer'); return; }
      snack(+f[1] ? f[1] + ' folder' + (+f[1] === 1 ? '' : 's') + ' deleted, ' + loSize(f[2]) + ' freed' + (+f[3] ? ', ' + f[3] + ' failed' : '') : 'Nothing was deleted');
      try { loadKeepers(true); } catch (x) { }
    });
  }
  $('t-left').onclick = function () {
    if (!HAS_KSU) return;
    var el = this;
    if (el.getAttribute('data-busy')) return;
    el.setAttribute('data-busy', '1');
    snack('Looking for leftover folders…');
    exec('sh /data/adb/modules/' + MODID + '/common/leftover.sh scan').then(function (r) {
      var out = String(r.stdout || ''), rows = [], tot = null;
      if (/^R\|nopkgs/m.test(out)) throw new Error('The list of installed apps could not be read, so nothing was checked.');
      out.split('\n').forEach(function (l) { var a = l.split('|'); if (a[0] === 'L' && a.length >= 4) rows.push(a); else if (a[0] === 'T') tot = a; });
      if (!tot) throw new Error('No answer from leftover.sh.');
      if (!rows.length) {
        modal('No leftover folders', '<p>Every folder in Android/data and Android/obb belongs to an app that is installed.</p>', [{ label: 'Close' }]);
        return;
      }
      rows.sort(function (x, y) { return (+y[3] || 0) - (+x[3] || 0); });
      modal('Delete ' + rows.length + ' leftover folder' + (rows.length === 1 ? '?' : 's?'),
        '<p>These apps are not installed any more, but their files are still there (' + esc(loSize(tot[2])) + ' in total):</p><ul class="lo-list">' +
        rows.map(function (a) { return '<li>' + esc(a[2]) + '<span>' + (a[1] === 'obb' ? 'obb, ' : '') + esc(loSize(a[3])) + '</span></li>'; }).join('') +
        '</ul><p class="wk-n">Game data (obb) of an app you want to install again is deleted too. Apps uninstalled with "keep data" are not listed, and every folder is checked again before it goes.</p>',
        [{ label: 'Cancel' }, { label: 'Delete', danger: true, fn: loClean }]);
    }).catch(function (e) {
      modal('Leftover folders unavailable', '<p>' + esc(e && e.message ? e.message : 'The command did not answer.') + '</p>', [{ label: 'Close' }]);
    }).then(function () { el.removeAttribute('data-busy'); });
  };

  /* charge calibration */
  var calTable = {};
  function fillLevels(cur) {
    var sel = $('in-charge_cool_level');
    if (!sel) return;
    var v = cur != null ? String(cur) : sel.value;
    var h = '<option value="0">Auto (from the mA value)</option>';
    for (var l = 1; l <= 15; l++) {
      h += '<option value="' + l + '">Level ' + l + (calTable[l] != null ? ': ' + (calTable[l] / 1000).toFixed(1) + ' A' : '') + '</option>';
    }
    sel.innerHTML = h;
    sel.value = /^([0-9]|1[0-5])$/.test(v) ? v : '0';
  }
  function renderCal(txt) {
    calTable = {};
    String(txt || '').split('\n').forEach(function (l) {
      var m = /^(\d+)=(\d+)$/.exec(l.trim());
      if (m) calTable[parseInt(m[1], 10)] = parseInt(m[2], 10);
    });
    fillLevels(cfg.charge_cool_level);
    var rows = [];
    String(txt || '').split('\n').forEach(function (l) {
      var m = /^(\d+)=(\d+)$/.exec(l.trim());
      if (m) rows.push(m[1] + ': ' + (parseInt(m[2], 10) / 1000).toFixed(1) + 'A');
    });
    var el = $('cal-info');
    if (!el) return;
    el.textContent = rows.length ? 'Measured levels: ' + rows.join(', ') : 'Not calibrated yet: the mA value is only estimated';
  }
  var calTimer = null;
  function pollCal() {
    exec('cat ' + DATA + '/charge_cal.progress 2>/dev/null').then(function (r) {
      var p = (r.stdout || '').trim().split('|');
      var el = $('cal-info');
      if (p[0] === 'run') {
        el.textContent = 'Calibrating\u2026 level ' + p[1] + ' of ' + (parseInt(p[2], 10) - 1) + ' (keep charging)';
      } else if (p[0] === 'done' || p[0] === 'error') {
        clearInterval(calTimer); calTimer = null;
        $('cal-btn').disabled = false;
        if (p[0] === 'error') { el.textContent = 'Calibration stopped: ' + (p[1] || 'error'); snack('Calibration stopped. Check the note above, then start again.'); return; }
        // A fresh calibration replaces the file: never let an older imported calibration
        // remain queued and overwrite these new levels on Save.
        pendingCal = null;
        exec('cat ' + DATA + '/charge_levels.conf 2>/dev/null').then(function (t) {
          renderCal(t.stdout);
          updateDirty();
          snack('Calibration done, applied at next boot');
        });
      }
    });
  }
  document.addEventListener('click', function (e) {
    if (!e.target || !e.target.closest || !e.target.closest('#cal-btn')) return;
    if (!HAS_KSU) return;
    modal('Calibrate charge levels?',
      'Keep the fast charger plugged in and the WebUI open. Every charger level is tested for about 20 seconds ' +
      '(5\u20136 minutes in total) and the real current is measured. Best below 70% battery and below 40\u00b0C. ' +
      'The original level is restored at the end; nothing keeps running afterwards.', [
      { label: 'Cancel' },
      { label: 'Start', primary: true, fn: function () {
        exec('[ "$(cat /sys/class/power_supply/battery/status 2>/dev/null)" = Charging ] || { echo notcharging; exit 0; }; ' +
             'rm -f ' + DATA + '/charge_cal.progress; ' +
             '(nohup sh /data/adb/modules/' + MODID + '/common/charge_cal.sh >/dev/null 2>&1 &); echo started').then(function (r) {
          if (/notcharging/.test(r.stdout)) { snack('Plug in the charger first, then start.'); return; }
          // A calibration that starts now supersedes an imported calibration still waiting for Save.
          pendingCal = null;
          updateDirty();
          $('cal-btn').disabled = true;
          $('cal-info').textContent = 'Calibration started\u2026';
          if (calTimer) clearInterval(calTimer);
          calTimer = setInterval(pollCal, 3000);
        });
      } }
    ]);
  });

  /* actions */
  $('save').onclick = function () { save(); };
  $('savereboot').onclick = function () {
    modal('Restart now?', 'Your phone restarts now. Unsaved changes are saved first.', [
      { label: 'Cancel' },
      { label: 'Restart', primary: true, fn: function () {
        (isDirty() ? save() : Promise.resolve(true)).then(function (ok) { if (ok) { snack('Restarting\u2026'); setTimeout(reboot, 600); } });
      } }
    ]);
  };
  $('refresh').onclick = function () {
    exec(sensCmd()).then(function (r) {
      if (r.errno) { snack('Could not read the sensors. Try again in a moment.'); return; }
      showSens(parseKV(r.stdout)); loadDrain(); loadBcal(); loadKeepers(); snack('Readings refreshed');
    });
  };
  $('loaderr-retry').onclick = function () {
    $('loaderr').hidden = true;
    load();
  };
  $('t-log').onclick = function () {
    exec('cat ' + DATA + '/boot.log 2>/dev/null || echo "No log yet."').then(function (r) {
      modal('Boot log', '<pre>' + esc(r.stdout || (HAS_KSU ? 'No log yet.' : 'No log in preview.')) + '</pre>', [{ label: 'Close', primary: true }]);
    });
  };
  $('t-defaults').onclick = function () { applyPreset(PRESETS[0]); };
  $('t-report').onclick = function () {
    if (!HAS_KSU) return;
    var D = DATA;
    exec(BK_FIND + 'f="$B/hypercool_bugreport_$(date +%Y%m%d_%H%M%S).txt"; D=' + D + '; M=/data/adb/modules/' + MODID + '; {' +
      ' echo "# HyperCool bug report $(date "+%Y-%m-%d %H:%M:%S")";' +
      ' echo "== device"; for p in ro.product.marketname ro.product.model ro.product.device ro.board.platform ro.soc.model ro.build.version.release ro.build.version.incremental ro.mi.os.version.incremental ro.build.display.id; do echo "$p=$(getprop $p)"; done;' +
      ' echo "kernel=$(uname -r)"; echo "root=$( [ -x /data/adb/ksud ] && /data/adb/ksud -V; magisk -c 2>/dev/null; [ -x /data/adb/apd ] && echo APatch)";' +
      ' echo "== module"; cat $M/module.prop; for x in disable remove update; do [ -e $M/$x ] && echo "flag: $x"; done; echo "last boot: $(cat $D/last_boot 2>/dev/null)";' +
      ' echo "== status"; cat $D/status.conf;' +
      ' echo "== keepers"; for k in soff_watch bat_watch heat_watch cache_keeper rr_watch cpu_watch; do p=$(cat $D/$k.pid 2>/dev/null); [ -n "$p" ] && echo "$k pid=$p $( [ -d /proc/$p ] && echo running || echo stopped)"; done; cat $D/soff_watch.state $D/rr_watch.state $D/compact.state $D/soff_radio.save $D/soff_sensors.save $D/f2fs_gc.state $D/f2fs_gc.meta $D/f2fs_gc.save $D/dexopt_auto.meta $D/dexopt_auto.run $D/dexopt_new.snap $D/dexopt_new.pending $D/dexopt_new.run $D/boot_tries $D/safe_mode 2>/dev/null; echo "== top battery use"; sh $M/common/topdrain.sh 10 2>&1 | head -n 16; echo "== top battery use, raw dump"; sh $M/common/topdrain.sh raw 2>&1 | head -n 70; echo "== job limit"; dumpsys jobscheduler 2>/dev/null | grep -E "^ *(min_ready_cpu_only_jobs_count|min_ready_non_active_jobs_count|max_cpu_only_job_batch_delay_ms|max_non_active_job_batch_delay_ms|conn_max_connectivity_job_batch_delay_ms)=";' +
      ' echo "== config"; cat $D/config.conf;' +
      ' echo "== battery"; dumpsys battery 2>/dev/null;' +
      ' echo "== cache keep log"; cat $D/cache_keep.log 2>/dev/null;' +
      ' echo "== cpu keeper"; cat $D/cpu_watch.state 2>/dev/null; cat $D/cpu_keep.list 2>/dev/null;' +
      ' echo "== core_ctl (prime cluster)"; P=; M=0; for x in /sys/devices/system/cpu/cpufreq/policy*; do m=$(cat $x/cpuinfo_max_freq 2>/dev/null); [ -n "$m" ] && [ "$m" -gt "$M" ] && { M=$m; P=$x; }; done; set -- $(cat $P/related_cpus 2>/dev/null); c=/sys/devices/system/cpu/cpu$1/core_ctl; echo "cpu=$1"; for n in enable min_cpus max_cpus; do echo "$n=$(cat $c/$n 2>/dev/null) mode=$(stat -c %a $c/$n 2>/dev/null)"; done; echo "isolated=[$(cat /sys/devices/system/cpu/isolated 2>/dev/null)] online=$(cat /sys/devices/system/cpu/cpu$1/online 2>/dev/null)"; grep -A12 "^CPU$1" $c/global_state 2>/dev/null;' +
      ' echo "== dexopt"; [ -f $D/dexopt/state ] && { cat $D/dexopt/state; tail -n 20 $D/dexopt/fail.log 2>/dev/null; };' +
      ' echo "== activity log (last 50)"; tail -n 50 $D/keeper.log 2>/dev/null;' +
      ' echo "== hibernate"; cat $D/hibernate.state 2>/dev/null;' +
      ' echo "== battery keeper"; cat $D/bat_watch.state $D/batp.node $D/batp.node2 $D/batp.save $D/batp.games 2>/dev/null; echo "== game mode"; cat $D/game.save 2>/dev/null;' +
      ' echo "== gpu"; K=/sys/class/kgsl/kgsl-3d0; for n in default_pwrlevel min_pwrlevel max_pwrlevel thermal_pwrlevel throttling idle_timer; do [ -e $K/$n ] && echo "$n=$(cat $K/$n 2>/dev/null)"; done;' +
      ' echo "== heat guard"; cat $D/heat_watch.state 2>/dev/null; echo; echo "limits:"; cat $D/heat.save 2>/dev/null; echo "apps held:"; cat $D/heat_bg.save 2>/dev/null;' +
      ' echo "== wake lock / alarm hunters"; echo "held now:"; cat $D/wlh.save 2>/dev/null; echo "alarm look:"; head -n 12 $D/alarm.prev 2>/dev/null; echo "slowed:"; grep "^alarm_hunt|" $D/backup/rom.bak 2>/dev/null;' +
      ' echo "== battery saver / low battery"; echo "low_power=$(settings get global low_power 2>/dev/null) data_saver=$(cmd netpolicy get restrict-background 2>/dev/null)"; ls $D 2>/dev/null | grep -E "^saver\\.(own|useroff|want)"; echo "low.save:"; cat $D/low.save 2>/dev/null;' +
      ' echo "== heat hours / measured capacity"; cat $D/heat.days 2>/dev/null; cat $D/cap.log 2>/dev/null;' +
      ' echo "== standby lists"; echo "protected: $(cat $D/protected.list 2>/dev/null | grep -c .) apps"; for x in app_hib dozewl_clean bg_block bg_data alarm_quota drain_monitor fastpair_off ble_soff; do echo "$x: $(cat $D/backup/rom.bak 2>/dev/null | grep -c "^$x|") records"; done; echo "hibernated: $(grep "^app_hib|" $D/backup/rom.bak 2>/dev/null | cut -d"|" -f4 | head -n 30 | tr "\\n" " ")"; echo "back to optimized: $(grep "^dozewl_clean|" $D/backup/rom.bak 2>/dev/null | cut -d"|" -f4 | head -n 30 | tr "\\n" " ")";' +
      ' echo "== boot log"; cat $D/boot.log 2>/dev/null || echo "(no boot log yet)";' +
      ' } > "$f" 2>&1 || { echo "write failed" >&2; exit 4; }; echo "OK|$f"').then(function (r) {
      var m = /OK\|(.+)/.exec(r.stdout || '');
      if (m) snack('Report saved: Download/HyperCool/' + m[1].trim().split('/').pop());
      else snack('Report failed: ' + ((r.stderr || '').trim().split('\n').pop() || 'error ' + r.errno) + '. Check free space in Download, then try again.');
    });
  };
  $('t-revert').onclick = function () {
    modal('Revert system changes now?',
      'Every setting, device_config flag, whitelist entry, permission and package changed by HyperCool is restored immediately. ' +
      'All system options are then switched off and saved. Kernel options are untouched (they reset on reboot anyway).', [
      { label: 'Cancel' },
      { label: 'Revert', danger: true, fn: function () {
        exec('sh ' + DATA + '/restore.sh --all').then(function (r) {
          F.forEach(function (f) { if (f.src === 'rom') cfg[f.k] = '0'; });
          syncInputs();
          save().then(function (ok) {
            if (!ok) { snack('System changes ' + (r.errno === 0 ? 'reverted' : 'partly reverted') + ', but the switched-off options could not be saved. Press Save before you restart.'); return; }
            snack(r.errno === 0 ? 'System changes reverted' : 'Revert finished with errors. Check the boot log, then try again.');
            kpNote(r.errno === 0 ? 'System changes reverted (manual)' : 'System changes reverted (partly)',
              r.errno === 0 ? 'every setting, flag, whitelist entry and package changed by HyperCool was put back; system options switched off'
                : 'some values were not accepted; see the boot log', 'restore');
          });
        });
      } }
    ]);
  };

  /* app cache card */
  var MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  function fmtTime(ep) {
    // 24-hour clock
    var d = new Date(ep * 1000);
    var p2 = function (n) { return (n < 10 ? '0' : '') + n; };
    return MON[d.getMonth()] + ' ' + p2(d.getDate()) + ', ' + d.getFullYear() + ', ' + p2(d.getHours()) + ':' + p2(d.getMinutes());
  }
  function fmtKB(kb) {
    if (kb >= 1048576) return (kb / 1048576).toFixed(2) + '\u2009GB';
    if (kb >= 1024) return (kb / 1024).toFixed(kb >= 102400 ? 0 : 1) + '\u2009MB';
    return kb + '\u2009KB';
  }
  var cacheTxt = '';
  function renderCache(txt) {
    cacheTxt = txt;
    var lines = String(txt || '').split('\n'), last = null, check = 0, skip = '';
    lines.forEach(function (l) {
      l = l.trim();
      var m = /^(\d+)\|(\d+)\|(\d+)(?:\|(\d+))?$/.exec(l);
      if (m) last = { kb: +m[1], apps: +m[2], t: +m[3], scanned: m[4] ? +m[4] : 0 };
      if (/^check=\d+$/.test(l)) check = +l.slice(6);
      if (/^skip=\d+\|\d+$/.test(l)) skip = l.slice(5);
    });
    $('cc-size').textContent = last ? fmtKB(last.kb) : 'Not cleaned yet';
    $('cc-lbl').hidden = !last;
    var na = last ? (last.scanned || last.apps) : 0;
    $('cc-apps').textContent = last ? na + (na === 1 ? ' app' : ' apps') : '–';
    $('cc-time').textContent = last ? fmtTime(last.t) : '–';
    var nx = '–';
    if (String(cfg.x_cache_auto) === '1') {
      var cd = Math.min(7, Math.max(1, parseInt(cfg.x_cache_days, 10) || 1));
      nx = check ? 'after ' + fmtTime(check + 86400 * cd) : (cd === 1 ? 'about 24 h' : 'about ' + cd + ' days') + ' after the next boot';
      if (skip) {
        var sp = skip.split('|');
        nx += ' (last check: ' + fmtKB(+sp[0]) + ', below ' + (cfg.x_cache_min || 0) + ' MB)';
      }
    } else nx = 'Off (enable "Auto clean app cache")';
    $('cc-next').textContent = nx;
  }
  $('cc-run').onclick = function () {
    if (!HAS_KSU) return;
    modal('Clean app cache now?', 'Every app’s cache is freed (pm trim-caches, or the cache folders directly when you keep the cache of some apps). Those apps are skipped. App data, logins and downloads are not touched. Apps rebuild their cache when they are used again.', [
      { label: 'Cancel' },
      { label: 'Clean', primary: true, fn: function () {
        snack('Cleaning app cache…');
        $('cc-run').disabled = true;
        exec('nice -n 19 sh /data/adb/modules/' + MODID + '/common/cache_clean.sh run force >/dev/null 2>&1; ' +
             'cat ' + DATA + '/cache_clean.last 2>/dev/null; echo; echo "check=$(cat ' + DATA + '/cache_clean.check 2>/dev/null)"; echo CLEAN_DONE').then(function (r) {
          $('cc-run').disabled = false;
          var out = String(r.stdout || '').replace(/^CLEAN_DONE\s*$/m, '');
          renderCache(out);
          var m = /^(\d+)\|(\d+)\|\d+(?:\|(\d+))?/m.exec(out);
          if (!/CLEAN_DONE/.test(r.stdout || '') || !m) { snack('Clean finished with errors. Check the boot log, then try again.'); return; }
          snack('Cleared ' + fmtKB(+m[1]) + ' from ' + (m[2] || 0) + ' apps');
        });
      } }
    ]);
  };

  /* one-shot actions (More) */
  function rcExcludes() {
    // protected apps + the components that must never be force-stopped
    var base = ['com.android.systemui', 'com.android.phone', 'android.process.acore', 'android', 'com.google.android.gms', 'com.google.android.gsf', 'com.xiaomi.xmsf', 'com.miui.powerkeeper', 'com.miui.securitycenter'];
    var extra = String(cfg.protect_pkgs || '').split(',').map(function (s) { return s.trim(); }).filter(function (s) {
      return /^[A-Za-z0-9._]+$/.test(s);
    });
    return base.concat(extra);
  }
  $('rc-run').onclick = function () {
    if (!HAS_KSU) return;
    var mode = $('rc-mode').value;
    modal('Clean RAM now (' + mode + ')?',
      mode === 'safe'
        ? 'Cached background processes are released. Open apps are not touched.'
        : (mode === 'aggressive'
          ? 'Every other user app that is running is force-stopped once. Stopped apps get no notifications and run no alarms until you open them again. Protected apps, the app on screen, keyboard, launcher, dialer and SMS app are skipped.'
          : 'Every running app except core system components, Google/Xiaomi push services and protected apps is force-stopped. Stopped apps get no notifications and run no alarms until opened again. Widgets and media sessions may restart.'), [
      { label: 'Cancel' },
      { label: 'Clean', primary: true, fn: function () {
        var ex = rcExcludes();
        var script = [
          'B=$(awk \'/MemAvailable/{print $2}\' /proc/meminfo); B=${B:-0}',
          'EX=/data/adb/hypercool/.rc_excl; : > $EX',
          'printf \'%s\n\' ' + ex.map(function (p) { return "'\''" + p + "'\''"; }).join(' ') + ' >> $EX',
          'FG=$(dumpsys activity activities 2>/dev/null | grep -m1 -E "mResumedActivity|topResumedActivity" | sed -n \'s/.* \\([^/ ]*\\)\\/.*/\\1/p\')',
          '[ -n "$FG" ] && echo "$FG" >> $EX',
          'for c in "cmd telecom get-default-dialer" "settings get secure sms_default_application" "settings get secure default_input_method"; do',
          '  p=$(eval "$c" 2>/dev/null | sed \'s#/.*##\'); [ -n "$p" ] && [ "$p" != "null" ] && echo "$p" >> $EX',
          'done',
          'H=$(cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME 2>/dev/null | tail -1 | sed \'s#/.*##\')',
          '[ -n "$H" ] && echo "$H" >> $EX',
          'N=0',
          mode === 'safe' ? 'am kill-all >/dev/null 2>&1' : [
            mode === 'aggressive' ? 'PKGS=$(pm list packages -3 --user 0 2>/dev/null | cut -d: -f2)' :
              'PKGS=$(pm list packages --user 0 2>/dev/null | cut -d: -f2)',
            'RUN=$(ps -A -o NAME 2>/dev/null | sed \'s/:.*//\' | sort -u)',
            'for p in $PKGS; do',
            '  [ -n "$RUN" ] && ! echo "$RUN" | grep -qx "$p" && continue',
            '  case "$p" in android|com.android.*|android.process.*|*ims*|*telephony*|*phone*|*bluetooth*|*nfc*|*wifi*|*wlan*|*qti*|*qualcomm*|*codeaurora*|*providers*|*inputmethod*|*systemui*|*settings*|*launcher*|*home*|*xmsf*|*powerkeeper*|*securitycenter*|com.google.android.gms*|com.google.android.gsf*) continue ;; esac',
            '  grep -qx "$p" $EX 2>/dev/null && continue',
            '  am force-stop "$p" >/dev/null 2>&1 && N=$((N+1))',
            'done'
          ].join('\n'),
          'rm -f $EX',
          'A=$(awk \'/MemAvailable/{print $2}\' /proc/meminfo); A=${A:-0}',
          'echo "DONE|$N|$(( (A - B) / 1024 ))"'
        ].join('\n');
        snack('Cleaning RAM…');
        exec(script).then(function (r) {
          var m = /DONE\|(\d+)\|(-?\d+)/.exec(r.stdout || '');
          if (m) {
            var freed = parseInt(m[2], 10);
            snack('RAM cleaned' + (mode === 'safe' ? '' : ', ' + m[1] + ' apps stopped') +
              (freed > 0 ? ', +' + freed + ' MB free' : ''));
            kpNote('RAM cleaned (manual, ' + mode + ')', (mode === 'safe' ? 'cached processes released' : m[1] + ' apps stopped') + (freed > 0 ? ', +' + freed + ' MB free' : ''));
          } else {
            snack('Clean finished with errors. Check the boot log, then try again.');
          }
        });
      } }
    ]);
  };
  $('t-junk').onclick = function () {
    if (!HAS_KSU) return;
    modal('Clean junk files now?',
      'Deletes crash dumps, ANR traces, tombstones, dropbox entries, WLAN and thermal logs, stale package cache, clears the logcat/dmesg buffers and runs fstrim on /data and /cache. Personal files are not touched. Gallery thumbnail caches are cleared too and are made again when needed.', [
      { label: 'Cancel' },
      { label: 'Clean', primary: true, fn: function () {
        var script = [
          'rm -rf /data/anr/* /data/tombstones/* /data/system/dropbox/* /data/system/package_cache/* 2>/dev/null',
          'rm -rf /data/vendor/wlan_logs 2>/dev/null',
          'for d in /data/media/0/.thumbnails /data/media/0/DCIM/.thumbnails /data/media/0/Pictures/.thumbnails /data/media/0/Movies/.thumbnails; do [ -d "$d" ] && rm -rf "$d"/* 2>/dev/null; done',
          'rm -f /data/vendor/thermal/thermal.dump /data/vendor/thermal/last_thermal.dump /data/vendor/thermal/thermal_history.dump /data/vendor/thermal/thermal_history_last.dump 2>/dev/null',
          'logcat -c >/dev/null 2>&1; dmesg -c >/dev/null 2>&1',
          'fstrim /data >/dev/null 2>&1; fstrim /cache >/dev/null 2>&1',
          'sync; echo JUNKDONE'
        ].join('\n');
        snack('Cleaning junk…');
        exec(script).then(function (r) {
          var ok = /JUNKDONE/.test(r.stdout || '');
          snack(ok ? 'Junk cleaned' : 'Clean finished with errors');
          kpNote('Junk files cleaned (manual)', ok ? 'crash dumps, ANR traces, old logs and thumbnails removed, fstrim done' : 'finished with errors');
        });
      } }
    ]);
  };

  /* navigation */
  /* keepers: which ones run, what each did last (keeper.log, last 50 lines) */
  var KP_SRC = { 'screen-off': 'Screen-off keeper', cpu: 'CPU cap keeper', refresh: 'Touch refresh rate keeper',
    heat: 'Heat guard', battery: 'Battery keeper', cache: 'Cache clean', calibration: 'Battery calibration', tools: 'Manual action', idle: 'Android daily battery stats',
    drain: 'Screen-off keeper', boot: 'Boot', restore: 'Restore', settings: 'Settings' };
  // feature / option names by config key (boot lines and Settings saved lines show names, not keys)
  var FK = null, FL = {}, FB = {};
  function kpMaps() {
    if (FK) return;
    FK = {};
    F.forEach(function (f) {
      FK[f.k] = f;
      (f.fields || []).forEach(function (x) { if (x && x.k) { FL[x.k] = x.label; if (x.bool) FB[x.k] = 1; } });
      if (f.text && f.text.k) FL[f.text.k] = f.text.label;
    });
  }
  // Show all filters: which sources each one shows
  var KP_FLT = [['all', 'All'], ['auto', 'Keepers'], ['manual', 'Manual'], ['drain', 'Idle drain']];
  // what the wake lock / alarm hunters did: keeper actions, with the app at the start of the details
  var KP_HUNT = /^(Wake lock stopped|Alarm-heavy app slowed)$/;
  function kpGroup(e) {
    if (e.k === 'drain' && KP_HUNT.test(e.a || '')) return 'auto';
    if (e.k === 'idle' || e.k === 'drain') return 'drain';
    if (e.k === 'tools' || e.k === 'settings' || /\(manual\)/.test(e.a)) return 'manual';
    return 'auto';
  }
  // warn / bad colour for a line: high drain, failed or partly done work
  function kpTone(e) {
    var a = e.a || '', r = e.r || '', m;
    if (e.k === 'idle' || e.k === 'drain') {
      if (/^Kept awake by /.test(a) || KP_HUNT.test(a)) return 'warn';
      if (/<[\d.]+%\/h/.test(a)) return '';
      m = /([\d.]+)%\/h/.exec(a);
      return !m ? '' : +m[1] > 2 ? 'bad' : +m[1] > 1 ? 'warn' : '';
    }
    if (e.k === 'boot') {
      m = /(\d+) partial, (\d+) failed/.exec(a);
      return !m ? '' : +m[2] > 0 ? 'bad' : +m[1] > 0 ? 'warn' : '';
    }
    if (a === 'Stopped') return /turned off in the settings/.test(r) ? '' : 'warn';
    if (/\bfailed\b|rejected|\(partly\)|Not started|not possible/i.test(a)) return 'warn';
    if (e.k === 'battery' && a === 'Battery hot') return 'bad';
    if (/(^|[^0-9])[1-9][0-9]* (of [0-9]+ )?(failed|not accepted)|gave up|did not|not readable|with errors|could not/i.test(a + ' ' + r)) return 'warn';
    return '';
  }
  function kpKeys(r) {
    kpMaps();
    return String(r).replace(/[a-z][a-z0-9_]{2,}/g, function (k) { var f = FK[k]; return f ? f.t : k; });
  }
  var kpLog = [], kpIdle = [], kpAll = [];
  // keeper.log has no year: a month after this one is from last year
  function kpKey(t, y) {
    var n = new Date(), mo = +t.slice(0, 2);
    return (y || (mo > n.getMonth() + 1 ? n.getFullYear() - 1 : n.getFullYear())) + '-' + t;
  }
  // "2026-11-16-03-12-40" -> year, "11-16 03:12:40"
  function kpAt(d) {
    var m = /^(\d{4})-(\d\d)-(\d\d)-(\d\d)-(\d\d)-(\d\d)/.exec(d || '');
    return m ? { y: m[1], t: m[2] + '-' + m[3] + ' ' + m[4] + ':' + m[5] + ':' + m[6] } : null;
  }
  function kpDays(days) {
    kpIdle = [];
    Object.keys(days || {}).forEach(function (k) {
      var d = days[k], a = kpAt(d.from), b = kpAt(d.to);
      // the step list is exact; Android's estimate leaves out power saver + Doze steps on some days
      if (!d.n && d.en) { d.n = d.en; d.h = d.eh; }
      if (!a || !b || !d.n || !(d.h > 0)) return;
      var rate = d.n / d.h;
      kpIdle.push({ t: b.t, y: b.y, k: 'idle', a: 'Idle drain ' + rate.toFixed(2) + '%/h',
        r: a.t.slice(0, 11) + ' to ' + b.t.slice(0, 11) + ': ' + d.n + '% lost in ' + d.h.toFixed(1) + ' h screen off' });
    });
    kpRender();
  }
  function kpParseLog(txt) {
    return (txt || '').split('\n').map(function (l) {
      var a = l.split('|');
      return a.length >= 4 ? { t: a[0], k: a[1], a: a[2], r: a.slice(3).join('|') } : null;
    }).filter(function (e) {
      // older builds logged every plain screen-on with all values back: routine, not shown any more
      return e && !(e.k === 'screen-off' && e.a === 'Screen on, values put back' && /^all \d+ back/.test(e.r));
    });
  }
  // "Kept awake by <package>": app name and a way to block it in the background
  var kpLbl = {};
  function kpLabel(pkg) {
    if (!(pkg in kpLbl)) { try { kpLbl[pkg] = nativeLabels([pkg])[pkg] || ''; } catch (x) { kpLbl[pkg] = ''; } }
    return kpLbl[pkg];
  }
  function kpList(k) { return String(cfg[k] || '').split(',').filter(Boolean); }
  // package names inside a line (hibernation, "also" apps of a drain line) shown as app names;
  // the labels of all lines are looked up in one call and kept
  var PKG_RE = /\b[a-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+){1,}\b/g;
  function kpPkgLine(e) {
    return (e.k === 'screen-off' || e.k === 'tools') && /^(Apps hibernated|Background apps closed)/.test(e.a || '') ||
      e.k === 'drain' && (/^Kept awake by /.test(e.a || '') || KP_HUNT.test(e.a || '')) ||
      e.k === 'heat' && e.a === 'Busy apps held';
  }
  function kpLabelAll(list) {
    var need = [];
    list.forEach(function (e) {
      if (!kpPkgLine(e)) return;
      (String(e.r || '').match(PKG_RE) || []).concat(String(e.a || '').match(PKG_RE) || []).forEach(function (p) {
        if (!(p in kpLbl) && need.indexOf(p) < 0) need.push(p);
      });
    });
    if (!need.length) return;
    var m = {};
    try { m = nativeLabels(need); } catch (x) { m = {}; }
    need.forEach(function (p) { kpLbl[p] = m[p] || ''; });
  }
  function kpNames(txt) { return String(txt).replace(PKG_RE, function (p) { return kpLbl[p] || p; }); }
  function kpApp(e) {
    var m = e.k === 'drain' && (/^Kept awake by ([A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+)$/.exec(e.a || '') ||
      KP_HUNT.test(e.a || '') && /^([A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+) /.exec(e.r || ''));
    if (!m) return '';
    return '<div class="kp-app">' + blkHtml(m[1]) + '</div>';
  }
  // Block in background button for one app (Recent activity, Apps holding wake locks)
  function blkHtml(p) {
    if (kpList('protect_pkgs').indexOf(p) >= 0) return '<span class="kx">In Protected apps, so it is not blocked</span>';
    var h = String(cfg.bg_block) === '1' && kpList('bg_block_pkgs').indexOf(p) >= 0 ? '<span class="kx">Already blocked in the background</span>'
      : '<button class="btn tonal kp-blk" data-pkg="' + esc(p) + '">Block in background</button>';
    h += String(cfg.bg_data) === '1' && kpList('bg_data_pkgs').indexOf(p) >= 0 ? '<span class="kx">Already without mobile data in the background</span>'
      : '<button class="btn tonal kp-dat" data-pkg="' + esc(p) + '">No mobile data in background</button>';
    return h;
  }
  function kpRows(list) {
    kpLabelAll(list);
    return list.slice().reverse().map(function (e) {
      var tn = kpTone(e), r = e.k === 'boot' ? kpKeys(e.r) : (kpPkgLine(e) ? kpNames(e.r) : e.r), a = e.a;
      var am = e.k === 'drain' && /^Kept awake by (\S+)$/.exec(a || ''), al = am ? kpLabel(am[1]) : '';
      if (al) a = 'Kept awake by ' + al;
      return '<li' + (tn ? ' class="' + tn + '"' : '') + '><div class="kh"><time>' + esc(e.t.slice(0, 11)) + '</time><span class="ka">' + esc(a) + '</span></div>' +
        '<div class="kd">' + esc(KP_SRC[e.k] || e.k) + (al ? ': ' + esc(am[1]) + ',' : r ? ':' : '') + (r ? ' ' + esc(r) : '') + '</div>' + kpApp(e) + '</li>';
    }).join('');
  }
  function kpBlock(p) {
    var l = kpLabel(p);
    modal('Block in background?', '<p><b>' + esc(l || p) + '</b>' + (l ? ' (' + esc(p) + ')' : '') + ' is added to <b>Block background apps</b>. ' +
      'It works normally while you have it open, but it cannot run at boot or while the phone is idle, so its notifications may not arrive.</p>' +
      '<p>Press <b>Save</b> afterwards. You can take it off the list any time.</p>', [
      { label: 'Cancel' },
      { label: 'Add to the list', primary: true, fn: function () {
        kpMaps();
        var b = kpList('bg_block_pkgs');
        if (b.indexOf(p) < 0) b.push(p);
        cfg.bg_block_pkgs = b.join(',');
        if ($('in-bg_block_pkgs')) $('in-bg_block_pkgs').value = cfg.bg_block_pkgs;
        cfg.bg_block = '1';
        if ($('in-bg_block')) $('in-bg_block').checked = true;
        if (FK.bg_block) changed(FK.bg_block);
        kpRender();
        snack('Added to Block background apps. Press Save to apply.');
      } }
    ]);
  }
  function kpDataOff(p) {
    var l = kpLabel(p);
    modal('No mobile data in the background?', '<p><b>' + esc(l || p) + '</b>' + (l ? ' (' + esc(p) + ')' : '') + '</p>' +
      '<p>This app cannot use mobile data while it is in the background. It works as usual while you have it open and on Wi-Fi, but its notifications and sync may wait until you are on Wi-Fi.</p>' +
      '<p>Press Save afterwards. You can take it off the list any time.</p>', [
      { label: 'Cancel' },
      { label: 'Add to the list', primary: true, fn: function () {
        kpMaps();
        var b = kpList('bg_data_pkgs');
        if (b.indexOf(p) < 0) b.push(p);
        cfg.bg_data_pkgs = b.join(',');
        if ($('in-bg_data_pkgs')) $('in-bg_data_pkgs').value = cfg.bg_data_pkgs;
        cfg.bg_data = '1';
        if ($('in-bg_data')) $('in-bg_data').checked = true;
        if (FK.bg_data) changed(FK.bg_data);
        kpRender();
        snack('Added to No mobile data in background. Press Save to apply.');
      } }
    ]);
  }
  // capture: the row underneath must not open or close on this tap
  document.addEventListener('click', function (e) {
    var b = e.target && e.target.closest ? e.target.closest('.kp-blk, .kp-dat') : null;
    if (!b) return;
    e.stopPropagation(); e.preventDefault();
    if (b.classList.contains('kp-dat')) kpDataOff(b.getAttribute('data-pkg'));
    else kpBlock(b.getAttribute('data-pkg'));
  }, true);
  function kpBind(root) {
    root.querySelectorAll('.kp-log li:not(.kp-empty)').forEach(function (li) { li.onclick = function () { li.classList.toggle('open'); }; });
  }
  function kpRender(out) {
    if (out !== undefined) kpLog = kpParseLog(out);
    kpAll = kpLog.concat(kpIdle).map(function (e, i) { return { e: e, s: kpKey(e.t, e.y), i: i }; })
      .sort(function (x, y) { return x.s < y.s ? -1 : x.s > y.s ? 1 : x.i - y.i; }).map(function (x) { return x.e; });
    $('kp-list').innerHTML = kpAll.length ? kpRows(kpAll.slice(-3))
      : '<li class="kp-empty">No activity yet. Cache cleans, app optimization, F2FS cleanup, heat events, wake lock and alarm hunters, low battery, manual actions and the daily idle drain show up here.</li>';
    $('kp-log').disabled = !kpAll.length;
    kpBind($('kp-list').parentNode);
    // the Idle drain card may have been drawn before the log arrived: draw it again with the log
    if (drainArgs) showDrain(drainArgs[0], drainArgs[1]);
  }
  /* keeper status: which background keepers run now (pid file + /proc), tap to open */
  var KS = [
    { p: 'soff_watch', n: 'soff_watch', st: 'soff_watch.state', k: 'screen-off', t: 'Screen-off keeper',
      on: ['wifi_keep', 'x_compact', 'soff_radio', 'soff_data', 'nr_off', 'drain_alert', 'wl_hunt', 'alarm_hunt', 'hibernate', 'f2fs_gc', 'x_dexopt_auto', 'x_dexopt_new'] },
    { p: 'cpu_watch', n: 'cpu_watch', st: 'cpu_watch.state', k: 'cpu', t: 'CPU cap keeper', list: 1 },
    { p: 'rr_watch', n: 'rr_watch', st: 'rr_watch.state', k: 'refresh', t: 'Touch refresh rate keeper', on: ['rr_adapt', 'rr_app'], skAny: 1 },
    { p: 'heat_watch', n: 'heat_watch', st: 'heat_watch.state', k: 'heat', t: 'Heat guard', on: ['heat_guard'], sk: 'heat_guard' },
    { p: 'bat_watch', n: 'bat_watch', st: 'bat_watch.state', k: 'battery', t: 'Battery keeper', on: ['chg_pause', 'bat_hist', 'temp_warn', 'low_bat', 'night_saver', 'charge_cool'], skAny: 1 },
    { p: 'cache_keeper', n: 'cache_clean', st: '', k: 'cache', t: 'Cache clean keeper', on: ['x_cache_auto'], sk: 'x_cache_auto' },
    { p: 'bcal_watch', n: 'bcal_watch', st: 'bcal.state', k: 'calibration', t: 'Battery calibration' }
  ];
  var KS_CMD = 'D=' + DATA + '; for k in ' + KS.map(function (x) { return x.p + ':' + x.n + ':' + (x.st || '-'); }).join(' ') + '; do ' +
    'p=${k%%:*}; r=${k#*:}; n=${r%%:*}; f=${r#*:}; q=$(cat "$D/$p.pid" 2>/dev/null); a=0; ' +
    'case "$q" in ""|*[!0-9]*) q="" ;; *) grep -q "$n" "/proc/$q/cmdline" 2>/dev/null && a=1 ;; esac; ' +
    's=""; [ "$f" != - ] && s=$(head -c 240 "$D/$f" 2>/dev/null | tr "\\n|" "  "); echo "ks|$p|$a|$q|$s"; done; ' +
    '[ -s "$D/cpu_keep.list" ] && echo "ks|cpu_list|1"; true';
  var ksOpen = false, ksRaw = '';
  // on = 1, or a value other than 0 (Cooler charging keeps its mA there)
  function ksKey(c, k) { var v = String(c[k]); return v === '1' || (k === 'charge_cool' && /^[1-9][0-9]*$/.test(v)); }
  function ksOn(x, c) { return (x.on || []).some(function (k) { return ksKey(c, k); }); }
  function ksRender(out) {
    if (out === undefined) out = ksRaw; else ksRaw = out;
    var run = {}, cpuList = false;
    String(out || '').split('\n').forEach(function (l) {
      var a = l.split('|');
      if (a[0] !== 'ks') return;
      if (a[1] === 'cpu_list') { cpuList = true; return; }
      run[a[1]] = { a: a[2] === '1', q: a[3] || '', s: (a.slice(4).join('|') || '').trim() };
    });
    // what the last boot applied decides what should run; the saved config only adds "next boot"
    var useLast = Object.keys(last || {}).length > 0, base = useLast ? last : saved;
    var nRun = 0, nDown = 0, rows = [];
    KS.forEach(function (x) {
      // a keeper that the saved settings turned off stops by itself (some at once): that is "Off"
      var r = run[x.p] || { a: false }, next = ksOn(x, saved), want = x.list ? cpuList : ksOn(x, base) && next;
      var bs = x.sk && status[x.sk] ? status[x.sk] : null;
      // a keeper shared by several features: started when one of them was applied at boot
      if (x.skAny) {
        var ons = x.on.filter(function (k) { return ksKey(base, k) && status[k]; });
        bs = ons.some(function (k) { return status[k].state === 'applied' || status[k].state === 'partial'; }) ? null :
          ons.length ? status[ons[0]] : null;
      }
      var lastEv = null;
      for (var i = kpLog.length - 1; i >= 0; i--) if (kpLog[i].k === x.k) { lastEv = kpLog[i]; break; }
      var cls, lbl, det;
      if (r.a) {
        nRun++; cls = 'applied'; lbl = 'Running';
        det = 'pid ' + esc(r.q) + (r.s ? ' &middot; ' + esc(r.s) : '');
      } else if (want && bs && (bs.state === 'skipped' || bs.state === 'failed')) {
        // the last boot did not start it, and says why
        cls = bs.state === 'failed' ? 'failed' : ''; lbl = bs.state === 'failed' ? 'Failed' : 'Skipped';
        if (bs.state === 'failed') nDown++;
        det = bs.det ? esc(bs.det) : 'Not started at the last boot.';
      } else if (want) {
        nDown++; cls = 'partial'; lbl = 'Not running';
        det = 'Turned on but not running: it stopped after the last boot. A reboot starts it again.';
      } else {
        if (!x.on && !x.list) return; // calibration: listed only while it runs
        cls = ''; lbl = 'Off';
        det = x.list ? 'No CPU cap or prime-core parking was applied at the last boot.' :
          next ? 'Turned on in the settings: starts at the next boot.' : 'Off in the settings.';
      }
      if (lastEv) det += '<br>Last: ' + esc(lastEv.t.slice(0, 11)) + ' ' + esc(lastEv.a) + (lastEv.r ? ', ' + esc(lastEv.r) : '');
      rows.push('<li><div class="kh"><span class="ka">' + esc(x.t) + '</span><span class="st ' + cls + '">' + lbl + '</span></div><div class="kd">' + det + '</div></li>');
    });
    $('ks-sum').textContent = !HAS_KSU ? 'Preview only' : (nRun || nDown) ?
      nRun + ' running' + (nDown ? ', ' + nDown + ' not running' : '') : 'No keeper is running';
    $('ks-list').innerHTML = rows.join('') || '<li class="kp-empty">No keeper is turned on.</li>';
    kpBind($('ks-list').parentNode);
  }
  $('ks-head').onclick = function () {
    ksOpen = !ksOpen;
    this.setAttribute('aria-expanded', ksOpen ? 'true' : 'false');
    $('ks-body').hidden = !ksOpen;
  };

  // Loaded on the first page load, whenever Home is opened and when the page becomes visible
  // again. A 3 s floor stops tab switches from starting one read after another.
  var kpBusy = false, kpLast = 0;
  function loadKeepers(force) {
    if (!HAS_KSU) { kpRender(''); ksRender(''); return Promise.resolve(); }
    var now = Date.now();
    if (!force && (kpBusy || now - kpLast < 3000)) return Promise.resolve();
    kpBusy = true; kpLast = now;
    return exec('tail -n 50 ' + DATA + '/keeper.log 2>/dev/null; echo @@KS; ' + KS_CMD).then(function (r) {
      var o = String(r.stdout || ''), i = o.indexOf('@@KS');
      kpRender(i < 0 ? o : o.slice(0, i));
      ksRender(i < 0 ? '' : o.slice(i + 4));
    }, function () { /* keep the list that is already shown */ }).then(function () { kpBusy = false; });
  }
  // a manual action from this page goes into the same activity log
  function kpNote(action, result, src) {
    if (!HAS_KSU) return;
    exec('[ -f /data/adb/modules/' + MODID + '/common/klog.sh ] && HC_DATA=' + DATA + ' . /data/adb/modules/' + MODID + '/common/klog.sh && klog ' + (src || 'tools') + ' ' +
      "'" + String(action).replace(/'/g, '') + "' '" + String(result).replace(/'/g, '') + "'").then(function () { loadKeepers(true); });
  }
  function kpShowLog() {
    var n = { all: kpAll.length, auto: 0, manual: 0, drain: 0 };
    kpAll.forEach(function (e) { n[kpGroup(e)]++; });
    modal('Activity log', '<p class="desc">Newest first: the last ' + kpLog.length + ' keeper and manual actions (at most 50)' +
      (kpIdle.length ? ' and ' + kpIdle.length + ' days of idle drain from Android\'s daily battery stats (Clear does not remove those)' : '') +
      '.</p><div class="apseg kp-flt">' + KP_FLT.map(function (x, i) {
        return '<button data-f="' + x[0] + '" aria-pressed="' + (i ? 'false' : 'true') + '"' + (i ? '' : ' class="on"') + (n[x[0]] ? '' : ' disabled') + '>' + x[1] + '</button>';
      }).join('') + '</div><ul class="kp-log all" id="kp-all">' + kpRows(kpAll) + '</ul>', [
      { label: 'Clear', fn: function () { exec(': > ' + DATA + '/keeper.log').then(function () { loadKeepers(true); snack('Activity log cleared'); }); } },
      { label: 'Close', primary: true }
    ]);
    var bs = $('m-body').querySelectorAll('.kp-flt button');
    bs.forEach(function (b) {
      b.onclick = function () {
        var f = b.getAttribute('data-f');
        bs.forEach(function (x) { var on = x === b; x.classList.toggle('on', on); x.setAttribute('aria-pressed', on ? 'true' : 'false'); });
        var l = f === 'all' ? kpAll : kpAll.filter(function (e) { return kpGroup(e) === f; });
        $('kp-all').innerHTML = l.length ? kpRows(l) : '<li class="kp-empty">Nothing here yet.</li>';
      };
    });
  }
  $('kp-log').onclick = function () { loadKeepers(true).then(kpShowLog); };

  function showPage(p) {
    document.querySelectorAll('.page').forEach(function (s) { s.classList.toggle('active', s.id === 'page-' + p); });
    document.querySelectorAll('.tab').forEach(function (t) {
      var on = t.getAttribute('data-page') === p;
      t.classList.toggle('active', on);
      if (on) t.setAttribute('aria-current', 'page'); else t.removeAttribute('aria-current');
    });
    window.scrollTo(0, 0);
    if (p === 'home') loadKeepers();
  }
  document.querySelectorAll('.tab').forEach(function (t) {
    t.addEventListener('click', function () { showPage(t.getAttribute('data-page')); });
  });

  /* swipe left / right to move between tabs */
  (function () {
    var sx = 0, sy = 0, st = 0, ok = false, main = document.querySelector('main');
    if (!main) return;
    main.addEventListener('touchstart', function (e) {
      ok = false;
      if (e.touches.length !== 1 || document.querySelector('.modal.show')) return;
      var t = e.target;
      if (t.closest && t.closest('input,select,textarea')) return;
      for (var el = t; el && el !== main; el = el.parentElement) {
        if (el.scrollWidth > el.clientWidth + 4 && /(auto|scroll)/.test(getComputedStyle(el).overflowX)) return;
      }
      sx = e.touches[0].clientX; sy = e.touches[0].clientY; st = Date.now(); ok = true;
    }, { passive: true });
    main.addEventListener('touchend', function (e) {
      if (!ok) return;
      ok = false;
      var c = e.changedTouches[0], dx = c.clientX - sx, dy = c.clientY - sy;
      if (Date.now() - st > 700 || Math.abs(dx) < 70 || Math.abs(dx) < Math.abs(dy) * 2) return;
      var list = [].map.call(document.querySelectorAll('.tab'), function (b) { return b.getAttribute('data-page'); });
      var cur = ((document.querySelector('.page.active') || {}).id || '').replace('page-', '');
      var n = list.indexOf(cur) + (dx < 0 ? 1 : -1);
      if (list.indexOf(cur) >= 0 && n >= 0 && n < list.length) showPage(list[n]);
    }, { passive: true });
  })();

  /* feature search */
  var SEC_T = {};
  SECTIONS.forEach(function (x) { SEC_T[x.id] = x.title; });
  function srchText(f) {
    var a = [f.t, f.d, f.x || '', f.k.replace(/_/g, ' ')];
    (f.fields || []).forEach(function (x) { a.push(x.label || ''); });
    (f.o || []).forEach(function (x) { a.push(x[1]); });
    if (f.text) a.push(f.text.label || '');
    // the English words keep working in another language too
    return (a.join(' ') + (HC.lang === 'en' ? '' : ' ' + a.map(HC.t).join(' '))).toLowerCase();
  }
  function srchRun() {
    var q = $('srch-in').value.trim().toLowerCase(), words = q ? q.split(/\s+/) : [], hits = [];
    F.forEach(function (f, i) {
      if (!$('it-' + f.k)) return;
      var hay = srchText(f), t = (HC.lang === 'en' ? f.t : HC.t(f.t)).toLowerCase();
      if (!words.every(function (w) { return hay.indexOf(w) >= 0; })) return;
      var sc = !q ? 0 : (t.indexOf(q) === 0 ? 3 : (t.indexOf(q) >= 0 ? 2 : (words.every(function (w) { return t.indexOf(w) >= 0; }) ? 1 : 0)));
      hits.push({ f: f, sc: sc, i: i });
    });
    hits.sort(function (a, b) { return b.sc - a.sc || a.i - b.i; });
    var list = $('srch-list');
    if (!hits.length) { list.innerHTML = '<div class="sr-empty">No feature matches \u201c' + esc(q) + '\u201d.</div>'; return; }
    list.innerHTML = hits.map(function (h) {
      var f = h.f, on = cfg[f.k] !== undefined && String(cfg[f.k]) !== '0';
      return '<div class="pk" data-go="' + esc(f.k) + '" role="button" tabindex="0"><div class="ph">' + icon(F_ICON[f.k]) + '</div>' +
        '<div class="nm"><b>' + esc(f.t) + '</b><small>' + esc(HC.t(SEC_T[f.s] || '')) + ', ' + esc(HC.t(on ? 'On' : 'Off')) + '</small></div></div>';
    }).join('');
  }
  function srchOpen() {
    $('srch').classList.add('show');
    $('srch-in').value = '';
    srchRun();
    setTimeout(function () { $('srch-in').focus(); }, 60);
  }
  function srchClose() { $('srch').classList.remove('show'); $('srch-in').blur(); }
  function srchGo(k) {
    var f = F.filter(function (x) { return x.k === k; })[0], el = $('it-' + k);
    if (!f || !el) return;
    srchClose();
    showPage(PAGE_OF[f.s] || 'kernel');
    openMore(k);
    setTimeout(function () {
      var bar = document.querySelector('.minibar');
      var off = bar ? bar.offsetHeight : document.querySelector('.topbar').offsetHeight;
      var top = el.getBoundingClientRect().top + window.pageYOffset - (off + 12);
      window.scrollTo(0, Math.max(0, top));
      el.classList.remove('hit'); void el.offsetWidth; el.classList.add('hit');
      setTimeout(function () { el.classList.remove('hit'); }, 1900);
    }, 30);
  }
  $('srch-open').addEventListener('click', srchOpen);
  $('srch-open-mini').addEventListener('click', srchOpen);
  $('srch-close').addEventListener('click', srchClose);
  $('srch').addEventListener('click', function (e) {
    if (e.target.id === 'srch') { srchClose(); return; }
    var g = e.target.closest ? e.target.closest('[data-go]') : null;
    if (g) srchGo(g.getAttribute('data-go'));
  });
  $('srch-list').addEventListener('keydown', function (e) {
    var g = e.target.closest ? e.target.closest('[data-go]') : null;
    if (g && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); srchGo(g.getAttribute('data-go')); }
  });
  $('srch-in').addEventListener('input', srchRun);

  /* back button / gesture closes the open dialog instead of leaving the WebUI */
  (function () {
    var stack = [], skip = 0;
    var mo = new MutationObserver(function (ms) {
      ms.forEach(function (m) {
        var el = m.target, open = el.classList.contains('show'), i = stack.indexOf(el);
        if (open && i < 0) {
          stack.push(el);
          el._hcReturn = document.activeElement;
          var first = [].filter.call(el.querySelectorAll('input,select,textarea,button,[tabindex]:not([tabindex="-1"])'), function (n) {
            return !n.disabled && !n.classList.contains('sr-only');
          })[0];
          if (first) setTimeout(function () { try { first.focus(); } catch (e) {} }, 30);
          try { history.pushState({ hc: el.id }, ''); } catch (e) {}
        } else if (!open && i >= 0) {
          stack.splice(i, 1);
          if (!el.hcByBack) { skip++; try { history.back(); } catch (e) { skip--; } }
          el.hcByBack = false;
          var back = el._hcReturn;
          el._hcReturn = null;
          if (back && back.focus) setTimeout(function () { try { back.focus(); } catch (e) {} }, 0);
        }
      });
    });
    document.querySelectorAll('.modal').forEach(function (el) { mo.observe(el, { attributes: true, attributeFilter: ['class'] }); });
    window.addEventListener('popstate', function () {
      if (skip > 0) { skip--; return; }
      var el = stack[stack.length - 1];
      if (el) { el.hcByBack = true; el.classList.remove('show'); return; }
      if (isDirty() && !document.querySelector('.modal.show')) showDiscard();
    });
  })();
  $('srch-in').addEventListener('keydown', function (e) {
    if (e.key === 'Escape') srchClose();
    if (e.key === 'Enter') { var g = $('srch-list').querySelector('[data-go]'); if (g) srchGo(g.getAttribute('data-go')); }
  });

  /* module state in the header */
  (function () {
    ['btemp', 'idrain', 'bcap'].forEach(function (id) {
      var el = $(id);
      if (!el) return;
      try {
        new MutationObserver(function (m, o) { el.classList.remove('ld'); el.removeAttribute('aria-label'); o.disconnect(); })
          .observe(el, { childList: true, characterData: true, subtree: true });
      } catch (e) { el.classList.remove('ld'); }
    });
  })();
  function updateState() {
    markPresets();
    var el = $('mstate');
    if (!el) return;
    var cls = 'idle', txt = 'Not applied yet';
    var c = { failed: 0, total: 0 };
    Object.keys(status).forEach(function (k) { c.total++; if (status[k].state === 'failed') c.failed++; });
    var pk = pendingKeys();
    var pend = isDirty() || pk.live.length + pk.boot.length > 0;
    if (!HAS_KSU) { cls = 'idle'; txt = 'Preview'; }
    else if (isDirty()) { cls = 'warn'; txt = 'Unsaved changes'; }
    else if (pk.boot.length) { cls = 'warn'; txt = 'Restart to apply'; }
    else if (pk.live.length) { cls = 'warn'; txt = 'Ready to apply'; }
    else if (c.total && c.failed) { cls = 'bad'; txt = c.failed + ' failed'; }
    else if (c.total) { cls = 'ok'; txt = 'Active'; }
    el.className = 'state ' + cls;
    el.innerHTML = '<i></i><span>' + esc(txt) + '</span>';
    var mini = $('mstate-mini');
    if (mini) {
      mini.className = 'state ' + cls;
      mini.innerHTML = '<i></i><span>' + esc(txt) + '</span>';
    }
    // "Restart to apply" can be tapped to bring the restart bar back
    [el, mini].forEach(function (x) {
      if (!x) return;
      var tap = HAS_KSU && pend;
      if (tap) { x.setAttribute('role', 'button'); x.setAttribute('tabindex', '0'); x.setAttribute('aria-label', txt + ': show the restart bar'); }
      else { x.removeAttribute('role'); x.removeAttribute('tabindex'); x.removeAttribute('aria-label'); }
      x.classList.toggle('tap', tap);
    });
  }

  /* config backup / restore */
  // first existing Download folder, works in the KernelSU WebUI shell
  var BK_FIND = 'B=""; for d in /sdcard/Download /storage/emulated/0/Download /data/media/0/Download; do ' +
    '[ -d "$d" ] && { B="$d/HyperCool"; break; }; done; [ -n "$B" ] || { echo "no Download folder" >&2; exit 2; }; ' +
    'mkdir -p "$B" || { echo "cannot create $B" >&2; exit 3; }; ';
  var SAFE_PATH = /^[A-Za-z0-9_\/.\-]+$/;

  function backupCfg() {
    if (!HAS_KSU) return;
    var head = '# HyperCool settings backup ' + new Date().toISOString().replace('T', ' ').slice(0, 16) +
      ' (HyperCool ' + (document.querySelector('[data-ver]').textContent || '') + ')';
    var lines = [head].concat(buildConfig().replace(/\n$/, '').split('\n')).map(function (l) {
      return "'" + l.replace(/'/g, '') + "'";
    });
    var cmd = BK_FIND +
      'f="$B/hypercool_$(date +%Y%m%d_%H%M%S).conf"; ' +
      'printf "%s\\n" ' + lines.join(' ') + ' > "$f" || { echo "write failed" >&2; exit 4; }; ' +
      'if [ -f ' + DATA + '/charge_levels.conf ]; then echo "# charger calibration (level=mA)" >> "$f"; ' +
      'grep -E "^[0-9]+=[0-9]+$" ' + DATA + '/charge_levels.conf | sed "s/^/cal_/" >> "$f"; fi; ' +
      'echo "OK|$f"';
    exec(cmd).then(function (r) {
      var m = /OK\|(.+)/.exec(r.stdout || '');
      if (m) {
        var name = m[1].trim().split('/').pop();
        snack('Backup saved: Download/HyperCool/' + name);
      } else {
        snack('Backup failed: ' + ((r.stderr || '').trim().split('\n').pop() || 'error ' + r.errno) + '. Check free space in Download, then try again.');
      }
    });
  }

  function niceName(path) {
    var m = /hypercool_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})\.conf$/.exec(path);
    return m ? m[3] + '/' + m[2] + '/' + m[1] + '  ' + m[4] + ':' + m[5] : path.split('/').pop();
  }

  function openRestore() {
    if (!HAS_KSU) return;
    exec(BK_FIND + 'echo "DIR|$B"; for f in $(ls -1t "$B"/hypercool_*.conf 2>/dev/null); do ' +
      'echo "F|$f|$(grep -c "^[a-z0-9_]*=" "$f")|$(grep -c "^cal_" "$f")"; done').then(function (r) {
      var dir = '', rows = [];
      String(r.stdout || '').split('\n').forEach(function (l) {
        var p = l.split('|');
        if (p[0] === 'DIR') dir = p[1];
        if (p[0] === 'F' && SAFE_PATH.test(p[1])) rows.push({ f: p[1], keys: p[2], cal: p[3] });
      });
      var body;
      if (!rows.length) {
        body = 'No backups yet in <b>' + esc(dir || 'Download/HyperCool') + '</b>. Use "Backup settings" first, ' +
          'or copy a <b>hypercool_*.conf</b> file into that folder.';
      } else {
        body = '<div class="hint" style="margin-bottom:10px">' + esc(dir) + '</div>' + rows.map(function (x) {
          return '<div class="bk"><div class="nm"><b>' + esc(niceName(x.f)) + '</b><small>' + esc(x.keys) + ' settings' +
            (x.cal !== '0' ? ', calibration included' : '') + '</small></div>' +
            '<button class="btn fill" data-rf="' + esc(x.f) + '">Restore</button>' +
            '<button class="btn tonal" data-df="' + esc(x.f) + '">Delete</button></div>';
        }).join('');
      }
      modal('Restore settings', body, [{ label: 'Close' }]);
    });
  }

  $('m-body').addEventListener('click', function (e) {
    var rb = e.target.closest ? e.target.closest('[data-rf]') : null;
    var db = e.target.closest ? e.target.closest('[data-df]') : null;
    if (rb) { var f = rb.getAttribute('data-rf'); if (SAFE_PATH.test(f)) { closeModal(); restoreFrom(f); } }
    if (db) {
      var g = db.getAttribute('data-df');
      if (!SAFE_PATH.test(g)) return;
      exec('rm -f "' + g + '"').then(function () { snack('Backup deleted'); openRestore(); });
    }
  });

  function restoreFrom(path) {
    exec('cat "' + path + '"').then(function (r) { applyBackupText(r.stdout); });
  }

  // load backup text into the form (shared by Restore and Import)
  function applyBackupText(text) {
    var kv = parseKV(text);
    var d = defaults();
    var known = Object.keys(d).filter(function (k) { return kv[k] !== undefined; }).length;
    if (known < 5) { snack('This file is not a HyperCool backup. Choose a hypercool_*.conf file.'); return; }
    kv = migrate(kv);
    Object.keys(d).forEach(function (k) {
      if (kv[k] === undefined) return;
      cfg[k] = String(kv[k]).replace(/[^A-Za-z0-9_.,=;:@-]/g, '');
    });
    cfg.cfg_ver = kv.cfg_ver || CFG_VER;
    F.forEach(function (f) {
      if (f.text && cfg[f.text.k] != null) cfg[f.text.k] = String(cfg[f.text.k]).replace(/\s+/g, '').replace(f.text.filter, '');
    });
    customMode = {};
    syncInputs();
    var cal = Object.keys(kv).filter(function (k) { return /^cal_\d+$/.test(k) && /^\d+$/.test(kv[k]); });
    var done = function () { snack('Backup loaded, check it and press Save'); updateDirty(); };
    if (!cal.length || !HAS_KSU) {
      // a calibration imported earlier must not leak into this backup
      dropCal();
      done();
      return;
    }
    var lines = ['# HyperCool charge level calibration (restored from backup)'].concat(cal.sort(function (a, b) {
      return parseInt(a.slice(4), 10) - parseInt(b.slice(4), 10);
    }).map(function (k) { return k.slice(4) + '=' + kv[k]; }));
    // shown now, written to charge_levels.conf only when Save is pressed
    pendingCal = lines;
    renderCal(lines.join('\n'));
    done();
  }

  function openImport() {
    modal('Import settings',
      '<div class="hint" style="margin-bottom:10px">Choose a <b>hypercool_*.conf</b> file from your phone, or paste the backup text below. ' +
      'Nothing is applied until you press Save.</div>' +
      '<label class="btn tonal filepick" style="display:block;text-align:center;margin-bottom:10px">Choose file' +
      '<input type="file" id="imp-file" class="sr-only" accept=".conf,.txt,text/plain,*/*"></label>' +
      '<div class="hint" id="imp-info" style="margin-bottom:6px">No file chosen</div>' +
      '<textarea id="imp-text" rows="7" spellcheck="false" placeholder="# HyperCool settings backup ..." aria-label="Backup text" ' +
      'style="width:100%;box-sizing:border-box;border-radius:var(--r-input);border:1px solid var(--line,#5a4650);background:var(--surf3);' +
      'color:var(--on);padding:10px;font:13px/1.4 monospace;resize:vertical"></textarea>',
      [{ label: 'Cancel' }, { label: 'Import', primary: true, fn: function () {
        var t = ($('imp-text') || {}).value || '';
        if (!t.trim()) { snack('Nothing to import. Paste a backup or choose a file.'); return; }
        applyBackupText(t);
      } }]);
  }
  $('m-body').addEventListener('change', function (e) {
    if (!e.target || e.target.id !== 'imp-file') return;
    var f = e.target.files && e.target.files[0];
    if (!f) return;
    if (f.size > 262144) { $('imp-info').textContent = 'File too large for a backup'; return; }
    var rd = new FileReader();
    rd.onload = function () {
      $('imp-text').value = String(rd.result || '');
      var n = Object.keys(parseKV(rd.result)).filter(function (k) { return defaults()[k] !== undefined; }).length;
      $('imp-info').textContent = f.name + ', ' + n + ' settings found';
    };
    rd.onerror = function () { $('imp-info').textContent = 'Could not read the file; paste its text instead'; };
    rd.readAsText(f);
  });

  $('t-backup').onclick = backupCfg;
  $('t-restore').onclick = openRestore;
  $('t-import').onclick = openImport;
  // open external links with Android's VIEW intent (KernelSU WebUI has no browser tabs)
  var SAFE_URL = /^https:\/\/[A-Za-z0-9.\/_-]+$/;
  function openUrl(u) {
    if (!SAFE_URL.test(u)) return;
    if (!HAS_KSU) { try { window.open(u, '_blank'); } catch (e) {} return; }
    exec("am start -a android.intent.action.VIEW -d '" + u + "' </dev/null >/dev/null 2>&1").then(function (r) {
      if (r.errno) { try { window.open(u, '_blank'); } catch (e) {} snack('Open ' + u); }
    });
  }
  document.querySelectorAll('[data-url]').forEach(function (el) {
    el.setAttribute('role', 'link');
    el.tabIndex = 0;
    el.onclick = function () { openUrl(el.getAttribute('data-url')); };
  });
  document.querySelectorAll('.press').forEach(function (el) {
    if (!el.hasAttribute('role')) el.setAttribute('role', 'button');
    if (!el.hasAttribute('tabindex')) el.tabIndex = 0;
  });
  document.addEventListener('keydown', function (e) {
    if (e.key !== 'Enter' && e.key !== ' ') return;
    var t = e.target;
    if (!t || !t.closest) return;
    if (t.closest('.xtoggle, button, a, select, textarea')) return;
    var host = t.closest('.press,[data-exp],[data-c],[data-lang]');
    if (host) {
      e.preventDefault();
      host.click();
    }
  });
  $('t-reboot').onclick = function () {
    modal('Restart now?', 'Your phone restarts now. Unsaved changes are saved first.', [
      { label: 'Cancel' },
      { label: 'Restart', primary: true, fn: function () {
        (isDirty() ? save() : Promise.resolve(true)).then(function (ok) { if (ok) { snack('Restarting\u2026'); setTimeout(reboot, 600); } });
      } }
    ]);
  };

  /* optimize apps (dex2oat) */
  var dx = { timer: null, labels: {}, phase: 'none', sel: [] };
  var DX_SH = 'sh /data/adb/modules/' + MODID + '/common/dexopt.sh';
  var DX_WHY = { user: 'Stopped by you', battery: 'Stopped: battery at 15% or lower and not charging (or the level could not be read)',
    storage: 'Stopped: less than 1 GB free storage (or it could not be read)', hot: 'Stopped: battery too warm or the temperature could not be read',
    noapps: 'No apps found', killed: 'Interrupted' };
  function dxLabel(pkg) {
    if (!(pkg in dx.labels)) {
      var m = nativeLabels([pkg]);
      dx.labels[pkg] = m[pkg] || '';
    }
    return dx.labels[pkg];
  }
  function dxDur(sec) {
    sec = Math.max(0, sec | 0);
    var h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), x = sec % 60;
    return h ? h + ' h ' + (m < 10 ? '0' : '') + m + ' min' : m ? m + ' min ' + (x < 10 ? '0' : '') + x + ' s' : x + ' s';
  }
  function dxParse(out) {
    var s = { cur: [], note: [] };
    String(out || '').split('\n').forEach(function (l) {
      var i = l.indexOf('=');
      if (i < 1) return;
      var k = l.slice(0, i), v = l.slice(i + 1);
      if (k === 'cur') { if (/^[A-Za-z0-9._]+$/.test(v)) s.cur.push(v); }
      else if (k === 'note') s.note.push(v);
      else s[k] = v;
    });
    s.total = parseInt(s.total, 10) || 0;
    s.ok = parseInt(s.ok, 10) || 0;
    s.fail = parseInt(s.fail, 10) || 0;
    s.start = parseInt(s.start, 10) || 0;
    s.end = parseInt(s.end, 10) || 0;
    s.now = parseInt(s.now, 10) || 0;
    if (!s.phase) s.phase = 'none';
    return s;
  }
  function dxRender(s) {
    var running = s.phase === 'running' && s.alive === '1';
    var phase = running ? 'running' : (s.phase === 'running' ? 'stopped' : s.phase);
    var why = s.phase === 'running' && !running ? 'killed' : s.reason;
    dx.phase = running ? 'running' : 'idle';
    var done = s.ok + s.fail;
    var pct = s.total ? Math.min(100, Math.floor(done * 100 / s.total)) : 0;
    if (phase === 'done') pct = 100;
    var show = phase !== 'none';
    $('dx-prog').hidden = !show;
    $('dx-fill').style.width = pct + '%';
    $('dx-pct').textContent = pct + '%';
    $('dx-cnt').textContent = done + ' / ' + s.total + ' apps';
    var now = $('dx-now');
    now.innerHTML = '';
    if (running) {
      if (s.cur.length) {
        var h = document.createElement('div');
        h.textContent = s.stopreq === '1' ? 'Stopping, finishing the apps below:' : 'Now compiling:';
        now.appendChild(h);
      }
      s.cur.forEach(function (p) {
        var d = document.createElement('div'); d.className = 'dxapp';
        var lb = dxLabel(p);
        d.textContent = lb || p;
        if (lb) { var sm = document.createElement('small'); sm.textContent = p; d.appendChild(sm); }
        now.appendChild(d);
      });
      s.note.forEach(function (t) {
        var d = document.createElement('div'); d.className = 'dxwarn'; d.textContent = t; now.appendChild(d);
      });
      if (!s.cur.length && !s.note.length) { var w = document.createElement('div'); w.className = 'dxapp'; w.textContent = 'Starting…'; now.appendChild(w); }
    }
    var el = running ? Math.max(0, s.now - s.start) : (s.end && s.start ? s.end - s.start : 0);
    $('dx-sum').textContent = show ? 'Done ' + s.ok + ', Failed ' + s.fail + (el ? ', ' + dxDur(el) : '') : '';
    $('dx-start').hidden = running;
    $('dx-stop').hidden = !running;
    $('dx-stop').disabled = s.stopreq === '1';
    $('dx-stop').textContent = s.stopreq === '1' ? 'Stopping…' : 'Stop';
    ['dx-mode', 'dx-jobs', 'dx-force', 'dx-scope', 'dx-pick'].forEach(function (id) { $(id).disabled = running; });
    dxLayout();
    var hint;
    if (running) hint = 'Pauses at 48°C and continues at 47°C. Stops at 15% battery without a charger or under 1 GB free storage.';
    else if (phase === 'done') hint = (s.mode === 'reset' ? 'Reset finished' : 'Finished') + (s.end ? ' ' + fmtTime(s.end) : '') + '.' + (s.fail ? ' Some apps failed, see the bug report in Tools.' : '');
    else if (phase === 'stopped') hint = DX_WHY[why] || 'Stopped';
    else hint = 'Not run yet.';
    $('dx-hint').textContent = hint;
    artLock();
  }
  function dxPoll() {
    if (!HAS_KSU) return Promise.resolve();
    return exec(DX_SH + ' poll 2>/dev/null').then(function (r) {
      if (r.errno) { dxRender({ phase: 'none' }); $('dx-hint').textContent = 'Could not read the optimization status.'; return; }
      var s = dxParse(r.stdout);
      dxRender(s);
      if (dx.phase === 'running') { if (!dx.timer) dx.timer = setInterval(function () { if (!document.hidden) dxPoll(); }, 2000); }
      else if (dx.timer) { clearInterval(dx.timer); dx.timer = null; }
    });
  }
  function dxLayout() {
    $('dx-force-row').style.display = $('dx-mode').value === 'reset' ? 'none' : '';
    $('dx-pick-row').style.display = $('dx-scope').value === 'sel' ? '' : 'none';
    $('dx-pick-txt').textContent = dx.sel.length ? dx.sel.length + (dx.sel.length === 1 ? ' app chosen' : ' apps chosen') : 'No apps chosen';
  }
  function dxSave() {
    try { localStorage.setItem('hc_dx', JSON.stringify({ m: $('dx-mode').value, j: $('dx-jobs').value, f: $('dx-force').checked ? 1 : 0, s: $('dx-scope').value, p: dx.sel })); } catch (e) { /* no storage */ }
  }
  function dxInit() {
    try {
      var v = JSON.parse(localStorage.getItem('hc_dx') || 'null');
      if (v) {
        if (/^(speed|speed-profile|everything|reset)$/.test(v.m)) $('dx-mode').value = v.m;
        if (/^[123]$/.test(String(v.j))) $('dx-jobs').value = String(v.j);
        $('dx-force').checked = v.f === 1;
        if (v.s === 'sel') $('dx-scope').value = 'sel';
        if (Array.isArray(v.p)) dx.sel = v.p.filter(function (x) { return typeof x === 'string' && /^[A-Za-z0-9._]+$/.test(x); });
      }
    } catch (e) { /* no storage */ }
    ['dx-mode', 'dx-jobs', 'dx-force', 'dx-scope'].forEach(function (id) {
      $(id).addEventListener('change', function () { dxSave(); dxLayout(); });
    });
    dxLayout();
  }
  $('dx-pick').onclick = function () {
    openPicker({ custom: {
      title: 'Apps to optimize',
      get: function () { return dx.sel.join(','); },
      done: function (chosen) { dx.sel = chosen.filter(function (x) { return /^[A-Za-z0-9._]+$/.test(x); }); dxSave(); dxLayout(); }
    } });
  };
  $('dx-start').onclick = function () {
    if (!HAS_KSU) return;
    if (art.phase === 'running') { snack('Android\'s optimizer is running. Stop it first.'); return; }
    var mode = $('dx-mode').value, jobs = $('dx-jobs').value, force = (mode !== 'reset' && $('dx-force').checked) ? 1 : 0;
    var picked = $('dx-scope').value === 'sel';
    if (picked && !dx.sel.length) { snack('Choose apps first, then start.'); return; }
    var who = picked ? (dx.sel.length === 1 ? '1 chosen app' : dx.sel.length + ' chosen apps') : 'Every app, system apps included';
    var body = mode === 'reset'
      ? (picked ? 'The ' + who + ' go' : 'Every app goes') + ' back to the default compilation of the ROM. Apps start a bit slower until Android compiles them again while idle and charging. Nothing is broken by this.'
      : who + (picked ? ' are' : ' is') + ' compiled in the background (' + mode + (force ? ', forced' : '') + '). This can take a long time, the phone gets warm and storage use can grow by 1 GB or more. ' +
        'It pauses at 48°C and continues at 47°C, and stops by itself at 15% battery (not charging) or under 1 GB free storage. ' +
        'Stop finishes the apps being compiled, then ends. A Play Store update of an app resets its compilation. Use Reset to default to undo.';
    modal(picked ? 'Optimize chosen apps?' : 'Optimize all apps?', body, [
      { label: 'Cancel' },
      { label: 'Start', primary: true, fn: function () {
        $('dx-start').disabled = true;
        var wl = picked ? 'mkdir -p ' + DATA + '; printf "%s\\n" ' + dx.sel.map(function (x) { return "'" + x + "'"; }).join(' ') + ' > ' + DATA + '/dexopt.list; ' : '';
        exec(wl + '(nohup ' + DX_SH + ' run ' + mode + ' ' + jobs + ' ' + force + (picked ? ' list' : '') + ' >/dev/null 2>&1 &); sleep 2; ' + DX_SH + ' poll 2>/dev/null').then(function (r) {
          $('dx-start').disabled = false;
          dxRender(dxParse(r.stdout));
          if (dx.phase === 'running' && !dx.timer) dx.timer = setInterval(function () { if (!document.hidden) dxPoll(); }, 2000);
          else if (dx.phase !== 'running') dxPoll();
          snack('Optimizing started');
        });
      } }
    ]);
  };
  $('dx-stop').onclick = function () {
    $('dx-stop').disabled = true;
    exec(DX_SH + ' stop; ' + DX_SH + ' poll 2>/dev/null').then(function (r) { dxRender(dxParse(r.stdout)); snack('Stopping after the current apps'); });
  };


  /* Android's own optimizer (pm art): the system dexopt job and the cleanup of old compiled files */
  var ART_SH = 'sh /data/adb/modules/' + MODID + '/common/art.sh';
  var art = { timer: null, run: false, clean: false, phase: 'none', busy: false };
  var ART_WHY = { user: 'Stopped by you', battery: 'Stopped: battery at 15% or lower and not charging (or the level could not be read)',
    storage: 'Stopped: less than 1 GB free storage (or it could not be read)', notemp: 'Stopped: the battery temperature could not be read',
    timeout: 'Stopped after 3 hours', busy: 'Optimize apps is running, wait until it ends', unsupported: 'This ROM has no such job', killed: 'Interrupted' };
  var ART_IDLE = 'Starts the job Android runs by itself while idle and charging. Clean old files removes compiled files Android no longer needs.';
  // "hotstart:47.5" = refused to start at 47.5 C, "hot:48.2" = stopped at 48.2 C
  function artWhy(code) {
    var m = /^(hotstart|hot):(.+)$/.exec(code || '');
    if (m) return m[1] === 'hot' ? 'Stopped: battery reached ' + m[2] + '\u00B0C (limit 48\u00B0C)' :
      'Not started: battery is ' + m[2] + '\u00B0C, it must be below 47\u00B0C';
    return ART_WHY[code] || 'Stopped';
  }
  function artLock() {
    var dxr = dx.phase === 'running', ar = art.phase === 'running';
    $('dx-start').disabled = ar;
    $('art-run').disabled = dxr || art.busy;
    $('art-clean').disabled = dxr || ar || art.busy;
  }
  function artRender(s) {
    var running = s.phase === 'running' && s.alive === '1';
    var phase = running ? 'running' : (s.phase === 'running' ? 'stopped' : s.phase || 'none');
    var why = s.phase === 'running' && !running ? 'killed' : s.reason;
    art.phase = running ? 'running' : 'idle';
    $('art-run').hidden = !art.run || running;
    $('art-clean').hidden = !art.clean || running;
    $('art-stop').hidden = !running;
    $('art-stop').disabled = s.stopreq === '1';
    $('art-stop').textContent = s.stopreq === '1' ? 'Stopping\u2026' : 'Stop';
    var hint;
    if (running) hint = s.stopreq === '1' ? 'Stopping. Android may finish the app it is compiling.' :
      'Running since ' + fmtTime(parseInt(s.start, 10) || 0) + '. HyperCool stops it at 48\u00B0C, at 15% battery without a charger, under 1 GB free storage or after 3 hours.';
    else if (phase === 'done') hint = 'Finished ' + fmtTime(parseInt(s.end, 10) || 0) + '.';
    else if (phase === 'failed') hint = s.reason ? 'Failed: ' + s.reason : 'Failed';
    else if (phase === 'stopped') hint = artWhy(why);
    else hint = ART_IDLE;
    $('art-hint').textContent = hint;
    artLock();
  }
  function artPoll() {
    if (!HAS_KSU) return Promise.resolve();
    return exec(ART_SH + ' poll 2>/dev/null').then(function (r) {
      if (r.errno) return;
      var s = parseKV(r.stdout), was = art.phase;
      artRender(s);
      if (was === 'running' && art.phase !== 'running') loadKeepers(true);
      if (art.phase === 'running') { if (!art.timer) art.timer = setInterval(function () { if (!document.hidden) artPoll(); }, 3000); }
      else if (art.timer) { clearInterval(art.timer); art.timer = null; }
    });
  }
  function artCaps() {
    if (!HAS_KSU) return Promise.resolve();
    return execBg('artcaps', ART_SH + ' caps 2>/dev/null').then(function (r) {
      if (r.errno) return;
      var o = parseKV(r.stdout);
      art.run = o.run === 'art' || o.run === 'legacy';
      art.clean = o.clean === '1';
      $('art-sec').hidden = !(art.run || art.clean);
      if (art.run) return artPoll();
      artRender({ phase: 'none' });
    });
  }
  $('art-run').onclick = function () {
    if (!HAS_KSU) return;
    modal('Run Android\'s optimizer now?',
      'Starts the same dexopt job Android runs by itself while the phone is idle and charging. It compiles only the apps Android thinks need it, so it can be short or take a long time, and the phone can get warm. ' +
      'HyperCool stops it at 48\u00B0C, at 15% battery without a charger, under 1 GB free storage or after 3 hours. Stop ends it early, and Android may finish the app it is compiling.<br><br>' +
      '<span style="color:var(--warn)">Warning: this runs a background process and uses extra battery until it ends.</span>', [
      { label: 'Cancel' },
      { label: 'Run', primary: true, fn: function () {
        art.busy = true; artLock();
        exec('(nohup ' + ART_SH + ' run >/dev/null 2>&1 &); true').then(function () {
          art.busy = false;
          art.phase = 'running';
          snack('Optimizer started');
          setTimeout(artPoll, 1500);
        });
      } }
    ]);
  };
  $('art-stop').onclick = function () {
    $('art-stop').disabled = true;
    exec(ART_SH + ' stop; ' + ART_SH + ' poll 2>/dev/null').then(function (r) { artRender(parseKV(r.stdout)); snack('Stopping'); });
  };
  $('art-clean').onclick = function () {
    if (!HAS_KSU) return;
    modal('Clean old compiled files?',
      'Android removes obsolete compiled files, such as those left by apps that are no longer installed.', [
      { label: 'Cancel' },
      { label: 'Clean', primary: true, fn: function () {
        art.busy = true; artLock();
        $('art-hint').textContent = 'Cleaning\u2026';
        execBg('artclean', ART_SH + ' clean 2>&1').then(function (r) {
          loadKeepers(true);
          art.busy = false;
          var o = String(r.stdout || ''), rc = (o.match(/(?:^|\n)rc=(\d+)/) || [])[1], msg, bad = false;
          var b = o.match(/Freed\s+(\d+)\s+bytes/);
          if (/^busy\s*$/m.test(o)) msg = 'Optimizing is running, wait until it ends';
          else if (/^none\s*$/m.test(o)) msg = 'This ROM has no such cleanup';
          else if (r.errno || rc !== '0') { bad = true; msg = 'Cleanup failed: ' + (o.split('\n')[0] || '').slice(0, 100); }
          else if (b) { var mb = +b[1] / 1048576; msg = 'Done, ' + (mb >= 1 ? mb.toFixed(1) + ' MB' : Math.round(+b[1] / 1024) + ' KB') + ' freed'; }
          else msg = 'Done';
          $('art-hint').textContent = msg;
          snack(msg, bad);
          artLock();
        });
      } }
    ]);
  };


  /* appearance */
  var CK = '<span class="ck"><svg viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg></span>';
  var MONO_SW = 'linear-gradient(135deg,#fafafa 0 50%,#171717 50%)';
  function apRefresh() {
    var T = window.HCTheme, s = T.get();
    $('ap-dark-sum').textContent = T.summary();
    $('ap-dark-sw').checked = T.isDark();
    $('ap-color-sum').textContent = T.colorName();
    $('ap-blur-sw').checked = !!T.get().b;
    var sw = $('ap-color-sw');
    if (s.c === 'dynamic') sw.style.background = '';
    else if (s.c === 'mono') sw.style.background = MONO_SW;
    else {
      var p = T.presets.filter(function (x) { return x.id === s.c; })[0];
      sw.style.background = p ? (p.sw || p.h) : '';
    }
  }
  function apDarkDlg() {
    var T = window.HCTheme;
    function body() {
      var s = T.get(), dark = T.isDark();
      return '<div class="aprow" data-a="master"><div class="l"><b>Use dark theme</b><span>' + (dark ? 'On' : 'Off') + '</span></div>' + swHtml('ap-m-sw', 'Use dark theme') + '</div>' +
        '<div class="apsep"></div>' +
        '<div class="apnote" style="margin-bottom:6px">Dark style</div>' +
        '<div class="apseg"><button data-v="standard" aria-pressed="' + (s.v === 'standard' ? 'true' : 'false') + '" class="' + (s.v === 'standard' ? 'on' : '') + '">Standard</button>' +
        '<button data-v="amoled" aria-pressed="' + (s.v === 'amoled' ? 'true' : 'false') + '" class="' + (s.v === 'amoled' ? 'on' : '') + '">AMOLED</button></div>' +
        '<div class="apnote">AMOLED uses a pure black background and saves battery on OLED screens.</div>' +
        '<div class="apsep"></div>' +
        '<div class="aprow" data-a="auto"><div class="l"><b>Follow system</b><span>Match your device\'s dark or light theme</span></div>' + swHtml('ap-a-sw', 'Follow system') + '</div>';
    }
    function wire() {
      var s = T.get();
      $('ap-m-sw').checked = T.isDark();
      $('ap-a-sw').checked = s.m === 'auto';
      $('ap-m-sw').onchange = function () { T.set({ m: this.checked ? 'dark' : 'light' }); apRefresh(); redraw(); };
      $('ap-a-sw').onchange = function () {
        if (this.checked) T.set({ m: 'auto' });
        else T.set({ m: T.isDark() ? 'dark' : 'light' });
        apRefresh(); redraw();
      };
      Array.prototype.forEach.call($('m-body').querySelectorAll('.apseg button'), function (b) {
        b.onclick = function () { T.set({ v: b.getAttribute('data-v') }); apRefresh(); redraw(); };
      });
      Array.prototype.forEach.call($('m-body').querySelectorAll('.aprow'), function (r) {
        r.onclick = function (e) {
          if (e.target.closest && e.target.closest('label.sw')) return;
          var sw = r.querySelector('input');
          if (sw) { sw.checked = !sw.checked; sw.onchange(); }
        };
      });
    }
    function redraw() { $('m-body').innerHTML = body(); wire(); }
    modal('Dark theme', body(), [{ label: 'Close', primary: true }]);
    wire();
  }
  function apColorDlg() {
    var T = window.HCTheme;
    function body() {
      var c = T.get().c, h = '';
      function row(id, name, sub, sw) {
        return '<div class="aprow' + (c === id ? ' sel' : '') + '" data-c="' + id + '" role="button" tabindex="0" aria-pressed="' + (c === id ? 'true' : 'false') + '"><span class="cs" style="background:' + sw + '"></span>' +
          '<div class="l"><b>' + esc(name) + '</b>' + (sub ? '<span>' + esc(sub) + '</span>' : '') + '</div>' + CK + '</div>';
      }
      var dsub = T.hasRoles() ? 'Accent taken from your wallpaper' : (T.hasMonet() ? 'The preset closest to your wallpaper color' : 'Wallpaper colors not found, staying black and white');
      // HyperCool's own colour first, then Mono and Dynamic, then the plain colours
      T.presets.forEach(function (p) { if (p.id === 'glacier') h += row(p.id, p.n, p.sub || '', p.sw || p.h); });
      h += row('mono', 'Mono', 'Black and white, the default', MONO_SW);
      h += row('dynamic', 'System (Dynamic)', dsub, 'linear-gradient(135deg,#1a73e8 0 34%,#d93025 34% 67%,#f9ab00 67%)');
      h += '<div class="apsep"></div>';
      T.presets.forEach(function (p) { if (p.id !== 'glacier') h += row(p.id, p.n, p.sub || '', p.sw || p.h); });
      return h;
    }
    function wire() {
      Array.prototype.forEach.call($('m-body').querySelectorAll('.aprow'), function (r) {
        r.onclick = function () {
          var id = r.getAttribute('data-c');
          T.set({ c: id });
          apRefresh();
          $('ap-c-list').innerHTML = body(); wire();
          var next = $('m-body').querySelector('.aprow[data-c="' + id + '"]');
          if (next && document.activeElement === document.body) next.focus();
          if (id === 'dynamic') monetRefresh(true, function () { if ($('ap-c-list')) { $('ap-c-list').innerHTML = body(); wire(); } });
        };
      });
    }
    modal('Colors', '<p class="desc" style="margin:0 0 8px">The accent color for switches, buttons, the active tab and icons. Backgrounds and text stay black and white.</p><div id="ap-c-list">' + body() + '</div>', [{ label: 'Close', primary: true }]);
    wire();
  }
  var monetAt = 0;
  function monetRefresh(force, done) {
    if (!HAS_KSU || window.HCTheme.get().c !== 'dynamic') return;
    var now = Date.now();
    if (!force && now - monetAt < 4000) return;
    monetAt = now;
    execBg('monet', 'sh /data/adb/modules/' + MODID + '/common/monet.sh').then(function (r) {
      var j = null;
      try { j = JSON.parse(String(r.stdout).trim().split('\n').pop()); } catch (e) { j = null; }
      if (j) window.HCTheme.setMonet(j);
      apRefresh();
      if (done) done();
    });
  }
  $('ap-dark-open').onclick = apDarkDlg;
  $('ap-dark').querySelector('.chev').onclick = apDarkDlg;
  $('ap-dark-sw').onchange = function () { window.HCTheme.set({ m: this.checked ? 'dark' : 'light' }); apRefresh(); };
  $('ap-color').onclick = apColorDlg;
  // Language: Automatic follows the phone; the page reloads in the new language
  function langName(c) { var l = HC.langs.filter(function (x) { return x.code === c; })[0]; return l ? l.name : c; }
  function apLangSum() {
    var p = HC.langPref();
    $('ap-lang-sum').textContent = p === 'auto' ? HC.t('Automatic') + ' (' + langName(HC.lang) + ')' : langName(p);
  }
  function apLangDlg() {
    var newL = isNew('ap_lang'); seenNew('ap_lang');
    var p = HC.langPref(), rows = [{ code: 'auto', name: HC.t('Automatic'), sub: HC.t('Same as the phone') }].concat(HC.langs);
    var html = rows.map(function (l) {
      var on = l.code === p;
      return '<div class="aprow" data-lang="' + esc(l.code) + '" role="button" tabindex="0" aria-pressed="' + on + '"><div class="l"><b data-noi18n>' + esc(l.name) + '</b>' +
        (l.sub || (l.en && l.en !== l.name) ? '<span' + (l.sub ? '' : ' data-noi18n') + '>' + esc(l.sub || l.en) + '</span>' : '') + '</div>' + (newL && NEW_LANGS.indexOf(l.code) >= 0 ? '<span class="tag t-new">New</span>' : '') + (on ? '<span class="lang-on" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg></span>' : '') + '</div>';
    }).join('');
    modal('Language', html, [{ label: 'Close', primary: true }]);
    Array.prototype.forEach.call($('m-body').querySelectorAll('[data-lang]'), function (r) {
      r.onclick = function () {
        var c = r.getAttribute('data-lang');
        if (c === p) { closeModal(); return; }
        HC.setLang(c);
        location.reload();
      };
    });
  }
  $('ap-lang').onclick = apLangDlg;
  if (isNew('ap_lang')) { var lm = document.createElement('div'); lm.className = 'meta'; lm.innerHTML = '<span class="tag t-new" id="new-ap_lang">New</span>'; $('ap-lang-sum').after(lm); }
  apLangSum();
  $('ap-blur-sw').onchange = function () { window.HCTheme.set({ b: this.checked ? 1 : 0 }); };
  $('ap-blur-txt').onclick = function () { var s = $('ap-blur-sw'); s.checked = !s.checked; s.onchange(); };
  document.addEventListener('visibilitychange', function () {
    if (document.hidden) return;
    monetRefresh();
    var h = document.getElementById('page-home');
    if (h && h.classList.contains('active')) loadKeepers();
  });
  apRefresh();

  /* version byline: hide it until the version string is available */
  function syncVerline() {
    document.querySelectorAll('.hbyline').forEach(function (line) {
      var ver = line.querySelector('[data-verlong]');
      line.classList.toggle('empty', !ver || !ver.textContent.trim());
    });
  }
  syncVerline();
  if (typeof MutationObserver !== 'undefined') {
    var verObs = new MutationObserver(syncVerline);
    document.querySelectorAll('[data-verlong]').forEach(function (v) {
      verObs.observe(v, { childList: true, characterData: true, subtree: true });
    });
  }

  /* detail panels: preset toggles are handled by #presets */
  document.addEventListener('click', function (e) {
    var b = e.target.closest && e.target.closest('.xtoggle');
    if (!b || b.hasAttribute('data-pdet')) return;
    toggleX(b);
  });

  /* compact header after the full header scrolls away */
  (function () {
    var head = document.querySelector('.topbar'), bar = $('minibar');
    if (!head || !bar) return;
    function syncBar() {
      var away = head.getBoundingClientRect().bottom <= 0;
      bar.classList.toggle('on', away);
      head.classList.toggle('away', away);
    }
    window.addEventListener('scroll', syncBar, { passive: true });
    window.addEventListener('resize', syncBar);
    syncBar();
  })();

  /* boot */
  try {
    cfg = defaults();
    saved = copy(cfg);
    // the first root read starts before the (slow) page draw; its answer is handled after the draw
    load();
    renderPresets();
    render();
    dxInit();
  } catch (e) {
    $('dev').textContent = 'Settings not loaded';
    $('devsub').textContent = '';
    $('loaderr-msg').textContent = (e && e.message ? e.message : 'The page could not start.') + ' Open the page again from the KernelSU manager.';
    $('loaderr').hidden = false;
  }
})();
