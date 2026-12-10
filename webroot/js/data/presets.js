// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Yudharn
// HyperCool WebUI: the Quick presets
var HC = window.HC || (window.HC = {});
(function () {
  'use strict';
  HC.PRESETS = [
    { n: 'Recommended', v: null },
    { n: 'Max battery', v: { cpu_cap: '88', cpu_cap_little: '80', prime_park: '0', gpu_cap: '1', gpu_idle: '1', walt_tune: '1', input_boost_off: '1',
        bg_cpuset: '1', bg_uclamp: '80', bg_sys_uclamp: '90', bg_rel: '1', blur_off: '1', cpu_idle: '1', ufs_pm: '1', vm_tune: '1', io_tune: '1', debug_off: '1',
        debug_props: '1', wakelock_block: '1', protect_apps: '1', app_bucket: '1', bg_block: '1', app_freezer: '1', doze_aggr: '3', devcfg_lock: '1', gms_doze: '1',
        scan_off: '1', loc_throttle: '2', net_save: '1', standby: '1', stats_reduce: '1', tracking_off: '1', debloat: '1', joyose_off: '1',
        log_reduce: '1', saver_policy: '2', saver_trigger: '20', saver_dim: '2', smart_px: '1', refresh_rate: '60', anim_scale: '50',
        x_kquiet: '1', x_net: '0', x_io: '1', x_xiaomi_fw: '1', x_sched: '1', x_ram_opt: '1', x_ram_level: '1', x_gms_freeze: '1', x_track: '1',
        x_log_nuke: '1', x_diag: '1', x_props: '1', x_cache_auto: '1', x_cache_min: '0', x_kpower: '1', x_vm_lite: '1', x_eas: '1', x_balanced: '1', x_kcommon: '1',
        soff_radio: '1', x_job_limit: '2', f2fs_gc: '1', x_dexopt_auto: '1', x_rpm: '1',
        bus_cap: '75', screen_res: '90', game_mode: '1', game_mode_fps: '60', game_mode_scale: '80', temp_warn: '1', x_eas_cstate: '1',
        drain_monitor: '1', alarm_quota: '24', fastpair_off: '1', ble_soff: '1', low_bat: '1' }, soft: true },
    { n: 'Cool gaming', v: { cpu_cap: '95', gpu_cap: '0', bus_cap: '0', gpu_idle: '1', gpu_idle_timer: '0', gpu_throttle: '0', gpu_idle_low: '0',
        walt_tune: '0', input_boost_off: '0', bg_cpuset: '1',
        cpu_idle: '1', ufs_pm: '1', vm_tune: '1', io_tune: '1', debug_off: '1', debug_props: '1', protect_apps: '1',
        bg_block: '1', app_freezer: '1', doze_aggr: '2', scan_off: '1', net_save: '1', standby: '1', stats_reduce: '1',
        tracking_off: '1', debloat: '1', log_reduce: '1', saver_policy: '1',
        x_kquiet: '1', x_net: '1', x_net_tcp: '1', x_io: '1', x_ram_opt: '1', x_ram_level: '1', x_multitask: '2', x_gms_freeze: '1', x_track: '1',
        x_log_nuke: '1', x_diag: '1', x_props: '1', x_cache_auto: '1', x_cache_min: '0', x_vm_lite: '1', x_eas: '1', x_eas_cstate: '1', x_balanced: '1', x_kcommon: '1',
        f2fs_gc: '1', x_dexopt_auto: '1',
        chg_pause: '1', chg_pause_temp: '45', chg_pause_game: '1', temp_warn: '1',
        drain_monitor: '1', fastpair_off: '1', ble_soff: '1' }, soft: true },
    { n: 'Custom', v: 'custom' },
    { n: 'Kernel only', v: 'kernel' },
    { n: 'All off', v: 'off' }
  ];

  HC.PRESET_INFO = [
    { i: 'star', d: 'Cooler cores, deeper sleep and safe defaults for most phones', x: 'Cooler big cores, a calmer governor, background apps on little cores, scheduler and governor tuning, deeper sleep with Maximum Doze, batched background jobs, adaptive refresh rate, messengers protected, safe Extras and auto cache clean' },
    { i: 'leaf', d: 'Strongest savings: 88% big-core and 80% little-core caps, strict Doze, little background work', x: '88% / 80% CPU caps, GPU one step lower, strict Doze, restricted background apps, 60 Hz, Extreme Battery Saver at 20%, Low-battery mode and the new standby switches. Your own choices for charging, history, refresh rate, ZRAM, Heat guard, Night saver and the hunters are kept' },
    { i: 'game', d: 'Full GPU speed for games, a cooler CPU and no heat from charging while you play', x: 'Full GPU speed (no GPU or bus cap, throttling off, stock idle timer), stock touch boost and governor, 95% big-core cap, Performance multitasking, low-latency network, no background scans, bypass charging while gaming or at 40 °C. Game battery mode, Heat guard and your other own choices are kept' },
    { i: 'sliders', d: '' },
    { i: 'cpu', d: 'Kernel tweaks only; every system option is switched off', x: 'Only kernel tweaks (including the Extras kernel options); every system option is switched off' },
    { i: 'power', d: 'Every feature off: the module changes nothing at the next boot' }
  ];

  HC.PRESET_SOFT = { wifi_keep: 1, rr_adapt: 1, x_zram: 1, x_multitask: 1, x_compact: 1, chg_pause: 1, bat_hist: 1,
    game_mode: 1, heat_guard: 1, night_saver: 1, wl_hunt: 1, alarm_hunt: 1, dozewl_clean: 1, app_hib: 1 };
})();
