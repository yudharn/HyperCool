// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Yudharn
// HyperCool WebUI: the feature groups of each page and the order inside them
var HC = window.HC || (window.HC = {});
(function () {
  'use strict';
  HC.SECTIONS = [
    // Kernel tab
    { id: 'heat', title: 'Heat and charging', color: 'var(--hot)',
      sub: 'A cooler phone while gaming, charging or in the sun',
      keys: ['heat_guard', 'temp_warn', 'charge_cool', 'chg_pause', 'game_mode'] },
    { id: 'cpu', title: 'CPU and GPU limits', color: '#ffb36b',
      sub: 'Lower top speeds: less heat and drain, a little less peak performance',
      keys: ['cpu_cap', 'cpu_cap_little', 'gpu_cap', 'bus_cap', 'gpu_idle', 'walt_tune', 'input_boost_off', 'bg_cpuset', 'prime_park'] },
    { id: 'kdrain', title: 'Deep sleep', color: '#ffb36b',
      sub: 'The chip and storage sleep longer and wake up less often',
      keys: ['cpu_idle', 'ufs_pm', 'vm_tune', 'io_tune', 'debug_off', 'wakelock_block'] },
    // System tab
    { id: 'soff', title: 'Screen off', color: 'var(--cool)',
      sub: 'Less drain while the phone lies in your pocket or on the table',
      keys: ['soff_prof', 'wifi_keep', 'soff_radio', 'soff_data', 'soff_sensors', 'nr_off', 'wl_hunt', 'alarm_hunt'] },
    { id: 'protect', title: 'Apps', color: '#c79bff',
      sub: 'Keep the apps you need alive, limit or put to sleep the others',
      keys: ['protect_apps', 'app_bucket', 'bg_block', 'bg_data', 'hibernate', 'app_hib', 'app_disable'] },
    { id: 'rdrain', title: 'Standby drain', color: 'var(--cool)',
      sub: 'Android Doze, Google services and background scanning',
      keys: ['doze_aggr', 'gms_doze', 'standby', 'app_freezer', 'x_preload', 'drain_monitor', 'alarm_quota', 'dozewl_clean', 'scan_off', 'loc_throttle', 'net_save', 'fastpair_off', 'ble_soff', 'devcfg_lock'] },
    { id: 'saver', title: 'Battery Saver', color: '#8be08b',
      sub: 'When and how strongly Battery Saver works',
      keys: ['saver_policy', 'saver_trigger', 'low_bat', 'night_saver', 'saver_dim'] },
    { id: 'screen', title: 'Screen', color: '#8be08b',
      sub: 'Refresh rate, resolution and effects: the screen uses the most power',
      keys: ['refresh_rate', 'rr_adapt', 'rr_app', 'screen_res', 'smart_px', 'anim_scale', 'blur_off'] },
    { id: 'bcheck', title: 'Battery check and history', color: '#ffb36b',
      sub: 'See where the battery goes (these only watch, they change nothing)',
      keys: ['drain_alert', 'bat_hist'] },
    { id: 'priv', title: 'Telemetry and logs', color: 'var(--on2)',
      sub: 'Less data collection and logging in the background',
      keys: ['tracking_off', 'stats_reduce', 'debug_props', 'log_reduce', 'debloat', 'joyose_off'] },
    { id: 'adv', title: 'Advanced', color: 'var(--on2)', sub: 'Timing of the one-shot apply and boot notification' },
    // Extras tab
    { id: 'xpower', title: 'Extra power saving', color: '#8be08b',
      sub: 'Kernel power-saving switches and less background memory work' },
    { id: 'xram', title: 'RAM', color: '#c79bff',
      sub: 'Memory, zram and how many apps stay open' },
    { id: 'xstore', title: 'Storage and app cache', color: 'var(--cool)',
      sub: 'App-cache cleaning, F2FS garbage collection and weekly app optimization' },
    { id: 'xk', title: 'Extra kernel tuning', color: '#ffb36b',
      sub: 'Extra kernel tweaks, safe options are on by default' },
    { id: 'xgoogle', title: 'Google services and telemetry', color: 'var(--cool)',
      sub: 'GMS ads/analytics and more telemetry off' },
    { id: 'xlog', title: 'Logging and diagnostics', color: '#8be08b',
      sub: 'Less logging and vendor diagnostics' }
  ];
})();
