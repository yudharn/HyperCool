# Changelog

> Current build: **v2.6.2 (262)**.

## v2.6.2 (262)

- Fixed: Adaptive refresh rate now listens only to the built-in touchscreen and buttons. A Bluetooth, USB or virtual HID device (smart band, remote, gamepad) could keep the CPU spinning after it disconnected or slept.
- Fixed: Android's own optimizer (Optimize apps) now starts only under 47 °C and stops after two readings at 48 °C, shows the real battery temperature in its status, and refuses to start when the temperature cannot be read. Clean old files is logged in Recent activity again, with the freed size or failure.

## v2.6.1 (261)

- New: Optimize new and updated apps (dex2oat), off by default: after you turn it on, only apps installed or updated from then on are compiled, one at a time and without force, after 10 min of screen-off. It uses the Compile mode you pick, the same start limits as Auto optimize apps, and the same result notification. Failed apps are not retried, an app updated again is queued again, and turning it off clears its snapshot so the next start begins fresh.
- New: Recent activity now shows the result of the new/updated apps optimization (App optimization (new/updated apps, auto)) separately from the weekly one, and Android's own optimizer (Optimize apps, Run now) logs its result too when it finishes, fails or is stopped.
- New: Android's own optimizer in Optimize apps: Run now starts the dexopt job Android runs by itself while idle and charging (`pm art dexopt-packages -r bg-dexopt`, or `cmd package bg-dexopt-job` on older ROMs), and Clean old files runs `pm art cleanup` to remove compiled files Android no longer needs. They show only when the ROM supports them, stop at 48 °C, at 15% battery without a charger, under 1 GB free storage or after 3 hours, and do not run alongside Optimize apps.
- New: Smart charge below 80%: on phones with the `smart_chg` switch (Xiaomi), Bypass Charging uses it again whenever the battery is under 80%, instead of staying on `mtbf_current`.
- Changed: Faster WebUI start: slow readings (idle drain, refresh rates, Monet) run in the background so the page can be tapped right away, and the last idle drain shows at once from cache.

## v2.6.0 (260)

- New: Apply now in the bottom bar applies the settings that can change live, without a reboot: CPU/GPU caps, refresh rate, Heat guard, Cooler charging and Bypass Charging, the screen-off and battery keepers, app lists and buckets, Doze and the other ROM settings. Turning a cap off puts the stock limits back first. Settings that only apply at boot still say "Restart to apply".
- New: Extra logging props off clears more switches: MIUI/HyperOS log levels and debug toggles, vendor kernel/RIL/modem logging, traced perf, StrictMode and ANR reporting.
- Changed: The Apply now texts are translated in every WebUI language.
- Fixed: Adaptive refresh rate no longer drops to an auto 30 Hz idle rate, which blanked the screen on some panels.
- Fixed: The unsaved-changes text in the bottom bar no longer collides with the Save button.

## v2.5.9 (259)

- New: Cooler charging has an "Only when the battery is warm" temperature: the current limit is held from that temperature up and let go 2 °C under it, so charging slows down before Bypass Charging pauses it.
- New: Top battery use offers Block in background and No mobile data in background for the app you tap, and Recent activity offers No mobile data in background too.
- New: Reset counters on Home clears Android's battery usage counters (`dumpsys batterystats --reset`), so drain can be compared from a fresh start. Battery history is kept.
- Changed: Fewer background jobs (Strong), Aggressive Doze (Maximum) and Adaptive refresh rate are on by default; an update turns them on only while they still hold the old default.
- Changed: The config moves to `cfg_ver=7`; existing values are migrated once.
- Changed: Adaptive refresh rate starts right after boot with the rates of the last boot, instead of waiting for the boot apply delay; the apply restarts it with the current settings.
- Changed: Fewer background jobs counts a batch size held at Android's own maximum (Android 15) as applied instead of a failure, and the flexible-jobs wording now says "prefer charging".
- Changed: The text of Reduce leftover kernel logging now names the soft-lockup and hung-task debug detectors that it also turns off (the hardware watchdog stays on).
- Removed: Adaptive screen-off power profile. The screen-off keeper still serves Keep Wi-Fi on, Location / Bluetooth, mobile data / NFC, sensors paused, wake lock and alarm hunters, hibernation, F2FS cleanup, app optimization and the drain alert. An old config keeps the unused keys harmlessly.
- Fixed: Sensors paused for apps during screen-off does not pause anything when the call or audio check cannot be read, instead of treating an empty answer as "no call, no audio".

## v2.5.8 (258)

- New: Stop app preloading (Xiaomi HyperOS / MIUI only, off by default) turns off the ROM's app prestart, preload, precache, smart cache, dex and startup-class preload and the Smart Power Control process restart for this boot.
- Changed: Disable debug and trace props and Extra logging props off also clear more IMS, radio, Bluetooth snoop, logkit and display driver log switches.
- New: No mobile data in background (Protected apps, off by default) uses Android's own Background data switch for the apps you pick; open apps and Wi-Fi are not affected.
- Changed: Cooler charging supports the thermal levels of older Snapdragon kernels (`system_temp_level`) and, on kernels with no charger level, sets the charge current limit itself (the stock value comes back on Revert).
- Changed: Bypass Charging also tries the charging switches of Google Pixel, wireless charging and more kernels, and the thermal levels of older Snapdragon phones as a current limit.

## v2.5.7 (257)

- Fixed: Bypass Charging now drops a charging switch only when the charger goes offline twice within 10 minutes, not after slips spread over days.
- New: Bypass Charging also tries more Xiaomi, Oplus and MediaTek charging switches; a switch is kept only after the check shows that it works.
- Fixed: Xiaomi navigation mode (`smart_chg`) is released in two steps (2, then 0 after 3 s), so charging comes back after a pause, a Revert or an uninstall.
- Changed: Bypass Charging resumes 2 °C below the pause temperature (it was 3 °C).
- Fixed: Revert, turning the module off and uninstalling also reset the JobScheduler flex policy (`x_job_limit` / `x_job_flex`).
- Changed: Disable kernel touch boost is now Lighter kernel touch boost. By default it keeps the boost but cuts it to 40 ms and drops the big-core push; Off is still available for the old behaviour.
- Changed: Adaptive refresh rate goes back to the idle rate 1 s after the last touch by default.
- Changed: Background apps on little cores and Scheduler and governor tuning are on by default, and Recommended includes them; an update turns them on if they still held the old default.
- Changed: The config moves to `cfg_ver=6`; existing values are migrated once. A config with the old Disable kernel touch boost on moves to Light (recommended).

## v2.5.6 (256)

- Changed: Background apps on little cores and Faster network connections are off by default. Turning Background apps on little cores on now takes only the top of the little cores' speed (background apps 80%, Android's own background work 90%, as a share of the little cores' top speed), so background work still finishes quickly. Values you set yourself are kept.
- Changed: GPU power collapse uses a 64 ms idle timer (a ROM that already uses a shorter one keeps it) and the stock start level after idle.
- Changed: Disable debug and trace props and Extra logging props off no longer set SurfaceFlinger, composer or RenderEngine debug props. Adaptive refresh rate and Disable UI blur keep theirs.
- New: Screen off, Sensors paused for apps — a while after the screen goes off, apps that still listen to sensors get no sensor data until the screen turns on. Skipped during a call, for apps playing audio, running a foreground service or in Protected apps.
- New: Fewer background jobs can also let flexible jobs wait for charging and a battery that is not low on Android 14 and newer.
- Changed: Reduce leftover kernel logging also stops kernel audit records and dnotify.
- Changed: The config moves to `cfg_ver=5`; existing values are migrated once, and anything set by hand keeps its old meaning.

## v2.5.5 (255)

- Fixed: Bypass Charging on a hot battery keeps the switch it already has instead of swapping it for the charger input cut, also after a reboot. An Auto input cut is kept for that boot only; after a reboot the bypass switches are tried again.
- Fixed: Xiaomi `smart_chg` (charging while navigating) now holds under 80% too: when the firmware drops the write-only switch and charging comes back, the normal value is written and then the paused value again.
- Fixed: A previously measured `mtbf_current` value is checked first on a hot battery, where the ROM may hold the current under what the 600 / 1200 mA steps need.
- Fixed: In Auto, the bypass switches get a new try every 30 minutes in the same boot instead of waiting for a reboot; the charger input cut stays the last resort.
- Fixed: Cooler charging's level is written back as soon as a bypass ends and watched for a minute, so a thermal level the firmware drops does not leave the charge current loose.
- Fixed: Keeper status names the switch actually in use while the charging is paused.
- Changed: While a game from the Bypass Charging list is in front and the charger is connected, the keeper looks every few seconds (the shorter of the 20 s and 5 s steps), so the bypass starts soon after the game opens. The Cooler charging level watch uses that step too.
- New: Recent activity notes when a charging pause ended because the charger was unplugged or went offline, with the switch that was in use.
- Fixed: A bypass switch that makes the charger go offline for a moment and come back within 15 s is treated as a renegotiation, not an unplug. If the same switch does it twice in a boot, it is dropped and another switch is used, with a line in Recent activity.
- Fixed: An `mtbf_current` value that ran into the limit (1 or less, 3000 or more) is not kept as the next pause's hold value.
- Changed: While waiting for the charger to come back after a pause, the keeper checks every few seconds.
- Fixed: Xiaomi `smart_chg` is tried before `night_charging`; a remembered `night_charging` is not used while `smart_chg` is present and has not failed twice on the phone (`night_charging` can make the charger drop off and renegotiate). After two failed checks, `night_charging` is used again.
- New: Arabic (العربية) with a right-to-left layout; the Language list marks it New. Automatic follows the phone's language.
- New: Extended telemetry block turns off Android's ad services (Privacy Sandbox: topics, ad measurement, on-device ad auctions and their logging) on Android 13 and newer.
- Changed: Network standby saving also keeps Android's Wi-Fi power saving on while the screen is off (`wifi_suspend_optimizations_enabled`).
- New: Clean junk files clears gallery thumbnail caches (`.thumbnails`), which are made again when needed.
- Changed: Disable debug and trace props also turns off Skia tracing.

## v2.5.4 (254)

- Fixed: Bypass Charging no longer picks a charging switch while the battery is hot and the ROM already keeps the charging very slow (under 300 mA). There every switch looks like it stops the charging, so a wrong one could be kept: a switch found before, also on another kernel release, is used as it is, otherwise the check waits for the next tick.
- Fixed: In Auto, a switch remembered as an input cut by an older check (format 2) is checked once more when the ROM had already cut the current down, so a real bypass is not missed.
- New: Xiaomi `qcom-battery/smart_chg` as a bypass switch (write-only, verified by the charge current), tried once on phones that remembered the `mtbf_current` regulation.
- Fixed: The current unit is read with `voltage_now` when `current_now` is small, so 12 mA is not taken for 12000 mA; the pause checks and the 150 mA bypass test use the right unit.
- Changed: Bypass results are stored in format 3; write-only switches count as applied by the charge current instead of the read-back value.

## v2.5.3 (253)

- New: WebUI translations — Indonesian, Simplified Chinese, Russian, French, Spanish, Polish, Turkish and Vietnamese, alongside English. Pick one in Tools, Language; Automatic follows the phone's language. A text without a translation, or whose English changed since it was translated, stays in English.
- Changed: The WebUI is split into `webroot/css/style.css`, `webroot/js` (app, theme, translations and feature data) and `webroot/lang/*.json`; `index.html` now holds only the markup.
- Changed: Feature data, presets and the What's New notes moved to `webroot/js/data/`. Google Sans is a woff2 in `webroot/fonts/` with its OFL there.

## v2.5.2 (252)

- Fixed: Bypass Charging now uses a real bypass first, then the 0 mA current limit, and only then cuts the charger input. A switch that leaves the phone running on the battery is not taken as a bypass.
- New: The bypass switch that passes the check is remembered and used right away at the next pause and after a reboot, without checking again; it is checked again after a kernel update, when another way is picked, or when it stops the charging (3 looks in a row).
- New: Many more bypass nodes (Samsung, ASUS, Xiaomi, Google, LG, MediaTek, OPPO, Huawei and others), plus Xiaomi `mtbf_current` current regulation for kernels without a real bypass: the battery current is held near 0 mA while the charger powers the phone. Restore and uninstall put `mtbf_current` back to 0.
- New: Bypass Charging has its own game list (`chg_pause_game_pkgs`); empty, it uses the Game battery mode list, or every installed game. Xiaomi night charging bypass starts from 80%.
- Changed: Default pause temperature is 45 °C (was 40 °C); `chg_pause_how` gains `limit` (0 mA current limit only); the WebUI feature is named Bypass Charging.
- Fixed: Cooler charging keeps the chosen current after a bypass or a replug instead of jumping above it; the battery keeper writes the level back.
- Fixed: The health HAL is no longer moved to the background cpuset, so battery mA readings stay current in the status bar.

## v2.5.0 (250)

- New: Wake lock hunter (`wl_hunt`, `wl_hunt_min`) — an app holding a wake lock too long with the screen off loses it until screen-on. Never music, navigation, calls or protected apps.
- New: Alarm hunter (`alarm_hunt`, `alarm_hunt_rate`) — apps waking the phone too often go to the rare bucket until opened. Clock, calendar and protected apps never.
- New: Low-battery mode (`low_bat`) — Battery Saver, Data Saver, idle apps to rare and background closed in 4 steps as the battery runs low; all put back on the charger.
- New: Night Battery Saver (`night_saver`) — Battery Saver between the hours you pick, on battery.
- New: Heat guard extras — hold busy background apps (`heat_guard_bg`), stop app optimizing on the charger (`heat_guard_dex`), Battery Saver when hot with the screen off (`heat_guard_saver`).
- New: Fewer alarms in Doze (`alarm_quota`), background drain monitor (`drain_monitor`), clean the not-optimized list (`dozewl_clean`), hibernate never-used apps (`app_hib`), Fast Pair off (`fastpair_off`), slower screen-off Bluetooth scans (`ble_soff`), exact alarms off in Block background apps (`bg_block_exact`).
- New: Battery history shows hours at 40/45 °C and capacity measured from charges; Battery health adds learned capacity and state of health; drain line shows asleep %.
- Changed: Heat guard and Cooler charging are no longer experimental.
- Changed: GPU starts at its lowest level after idle (`gpu_idle_low`), perfmgr off, huge pages off, smaller trace buffer, MTU probing.
- Changed: Quick presets moved under Recent activity; Max battery adds the new switches; Cool gaming retuned for games (GPU throttling off, no GPU/bus cap, bypass charging).
- Changed: WebUI grouped by purpose with jump buttons, New tags, shorter explanations, HyperCool colour from the logo.
- Changed: Recent activity and the bug report include the new features.
- Fixed: "Applies after restart" stuck on Lower refresh rate for chosen apps.
- No new keeper: everything runs in the existing keepers or once at boot.

## v2.4.2 (242)

- Fixed: Bluetooth and NFC are put back reliably after a screen-off. The radio restore read its save file on stdin, so a `settings get` inside the loop could consume the next line: the Bluetooth entry after Location and the NFC entry after mobile data were skipped, and the emptied save file lost them, leaving those radios off. The save files are now read on fd 3, so every entry is handled; the same fix covers the fallback used at boot, on Revert and when the module is disabled.
- Fixed: Heat guard's `settings get` no longer reads the keeper's stdin.

## v2.4.1 (241)

- New: 5G off during screen-off and heat — off by default, Android 12 or newer. After the screen has been off for the minutes you pick (1–60), and / or while Heat guard cools the phone, 5G is switched off and 4G kept. Only the NR type is taken out of the SIM's allowed network types (the same setting as Settings > SIM); every other type is kept and read back. Never during a call or while the hotspot / USB tethering is on: it waits and tries again every minute. A network type you change yourself meanwhile is kept, and 5G comes back at screen-on, at cool-down, at boot, on Revert and on uninstall. New settings `nr_off`, `nr_off_soff`, `nr_off_min` and `nr_off_heat`.
- New: Lower refresh rate for chosen apps — off by default. While one of the apps you list is on screen, the refresh rate is capped at the rate you pick (30–120 Hz, default 60, limited to the panel's modes in the WebUI). Works with Adaptive refresh rate, or on its own: then the rate the ROM had comes back when you leave the app. The app in front is checked on each touch and a moment after it, at most once a second, so watching a video costs nothing. Heat guard can still go lower. New settings `rr_app`, `rr_app_pkgs` and `rr_app_hz`.
- New: Temperature warning says why — the warning now names the busiest app (CPU over 2 s, apps at 10% of a core or more, otherwise the busiest process at 25% or more), the GPU load (30% or more), the charging power in watts, the screen state and how fast it heated up. New setting `temp_warn_cause`.
- New: Early temperature warning — off by default. Warns at 3 °C in 5 minutes from 4 °C below the limit instead of only at the limit; the next warning comes after it was 3 °C below where the early warning went out, and the limit still warns once more. New setting `temp_warn_rise`.
- Changed: Heat guard's "Battery hot" line says "5G off" when the 5G trigger is active, and the module description reports "screen-off keeper running" when 5G off is the only screen-off feature that is on.
- Changed: What's New shows this build, and the README lists the new options.
- Fixed: 5G and the ROM refresh values left by a keeper that was killed are put back at boot, on Revert, when the module is disabled and on uninstall.
- Fixed: wishes of keepers from before a boot are cleared, so 5G is not switched off on a stale wish.
- Fixed: the screen-off keeper puts 5G back at screen-on even when a call or tethering blocked it earlier, and tries again until it succeeds.
- Fixed: the refresh rate is written again when Heat guard's cap appears or goes, so the two keepers do not leave a stale value behind.
- Fixed: an app-only refresh keeper stops when its own setting is turned off, and Keeper status shows its mode, the chosen app count and whether an app cap is active.

## v2.4.0 (240)

- New: Game battery mode — off by default. Games get Android's battery mode with a 60 FPS cap and a lower render resolution, so they run cooler. On Android 13 the games to use are picked from the list; on Android 14+ every installed game is detected automatically.
- New: Pause charging / bypass charging — off by default. Charging pauses at the temperature or level you pick, or while a game is open, and the charger powers the phone instead. Kernels without a charging switch get bypass through a 0 mA charge current. Qualcomm and MediaTek.
- New: Battery history and temperature warning — off by default. A 48 h chart of level, temperature and screen-on / screen-off drain on Home, and a notification when the battery gets too hot.
- New: Leftover app folders — a new one-shot action finds Android/data and Android/obb folders of apps that are no longer installed, shows them and deletes them when you confirm.
- New: Memory bus frequency cap — off by default, Qualcomm. The RAM and system cache bus stays below its top speed for less heat under heavy load, with a lock so the ROM cannot raise it again.
- New: Lower screen resolution — off by default. The whole screen is drawn at 90, 80 or 75% with the same sizes on screen; the old values come back when it is turned off.
- Changed: C-state aware scheduler — Energy Aware Scheduler now also prefers cores that are awake or lightly asleep, on kernels that have the switch.
- Changed: Charge limit ~80% removed — the Xiaomi night charging limit and its keeper are gone. Use Pause / bypass charging instead; a limit set by an older version is released at the next boot.
- Changed: More charging-switch candidates: also Samsung (ac / dc charging_enabled, batt_slate_mode, stop_charge), Huawei (huawei_charger), Oplus (oplus_chg, google charger), Nubia (nubia_charge), LG (lge-unified-nodes), Transsion (CCIChargerSwitch, smb1357) and generic nodes; the battery keeper records a switch that leaves the battery Discharging as a cut and rejects it while gaming.

## v2.3.8 (238)

- New: Background app hibernation (off by default). User apps and preinstalled apps with launcher icons can be stopped a few minutes after the screen turns off, or closed manually from Home. Stop mode keeps apps asleep until opened; Close background processes only is the gentler option. Charging, protected, in-use, alarm-clock, default, and system-critical apps are skipped.
- New: `hibernate`, `hibernate_min`, and `hibernate_mode` settings in the WebUI, with hibernation results and skipped-app counts in Recent activity.
- New: System-background CPU tuning through `bg_sys_uclamp` and `bg_sys_latency`, reducing unnecessary scheduling work while allowing Android background tasks to share awake cores.
- New: TCP tuning through `x_net_tcp`, selecting the best available congestion control and configuring SACK, ECN, low latency, and timestamps. This option is now part of Faster network connections.
- Changed: HyperCool (Glacier) is available again as the original accent preset.
- Changed: Recent activity displays package labels and hibernation keeper status.
- Changed: The Home screen shows the last measured screen-off drain alongside the current estimate.
- Changed: The WebUI includes a What's New dialog for the current build.
- Changed: Routine screen-on keeper entries are no longer written to Recent activity.
- Fixed: Camera resolver packages such as `com.android.camera2` are excluded from hibernation to avoid stopping the camera on ROMs where the camera uses a resolver package.

## v2.3.7 (237)

- New: Wake sources report: kernel wakeup statistics in plain names (Mobile data, Wi-Fi, Apps and Android, Android system, Alarms and timers, Battery and charging, …), with how much of the time the phone was awake since "Mark start", sorting by awake time or wake-ups, and "Apps and Android" opening the apps that held wake locks. Read only.
- New: CPU use now: the busiest processes over 2 seconds as a share of the whole CPU, in plain names; the measurement itself and the root manager are left out, and reading `/proc` uses shell builtins only.
- New: Screen-off drain check (off by default): each screen-off period of 30 min or more without the charger is logged in Recent activity, with a notification when the drain is high (1 h or more, 2% or more lost, at the rate you pick) and the user app that held the most wake locks when the drain was 1%/h or more.
- New: `drain_alert`, `drain_alert_rate`, `drain_alert_notify`, `drain_cause` and `drain_cause_min` in the WebUI, read live by the keeper. App wake-lock rows and drain lines also get a "Block in background" button.
- Changed: `stats_reduce` now also turns off activity and foreground-service start logs and the disk stats logging job.
- Changed: the app wake-lock list reads `dumpsys batterystats --charged` (text, without the battery history), counts only per-uid partial wake locks, and gets package names from `cmd package list packages -U`.
- Changed: the screen-off drain check is off by default for new installs.
- Fixed: a charger plugged in during a screen-off period is detected from Android's `battery_status` events (with wake-up checks as a fallback), so those periods are left out even when `drain_cause` is off.
- Fixed: the drain check reads battery stats in the background with its own per-period mark (`wk.chk.<n>`), so a slow `dumpsys` never holds the keeper and a quick screen-off cannot clear its mark.
- Fixed: the module description reports "screen-off keeper running" when `drain_alert` is the only active keeper feature, and no drain line is logged when the drain check is off.

## v2.3.6 (236)

- Changed: The WebUI now always uses the Mono look. The Mono theme switch is gone, and Colors changes only the accent used by switches, buttons, the active tab and icons; backgrounds and text stay black and white.
- Changed: Each accent color now has its own dark and light palette. System (Dynamic) uses the wallpaper palette, or the preset closest to the wallpaper color, with Blue as the fallback for a grey wallpaper.
- Changed: Existing theme settings migrate automatically. Mono on or the old Glacier color becomes Mono, a color chosen with Mono off stays as the accent, new installs follow the system dark/light setting, and installs that already used the WebUI keep the Dark default.
- New: Tapping "N unsaved changes" opens a review with every changed setting and its old to new value before Save.
- Changed: "Saved, restart to apply" hides after 5 seconds; tap the "Restart to apply" pill in the header to show the bar again.
- New: Temperature, idle drain and battery health show a loading placeholder until their first reading arrives.
- Changed: The "Applies after restart" tag now has an icon, the old risk dot is gone, and the risk line is shown in the feature details.
- New: More feature details explain how the option works, including CPU idle states, UFS power saving, I/O accounting, Wi-Fi/Bluetooth scanning, network standby, telemetry, logging, Battery Saver trigger, refresh rate, animation scale, apply delay, boot notification, network stack tuning, cache-clean notification and background memory work.

## v2.3.5 (235)

- New: Keeper status on Home: a tap-to-open table with every background keeper, its Running / Off / Not running / Skipped / Failed state, pid, detail and last event.
- New: Show all activity view with All, Keepers, Manual and Idle drain filters. The 3 newest events stay on Home, and high drain or failed work is coloured.
- New: The activity log keeps the last 50 events (was 30) and now includes the boot result with the features that failed or were partial, saved setting changes, and Revert and restore actions.
- New: Screen-off drain is recorded for each screen-off period of at least 30 minutes, and daily idle drain history comes from Android's battery stats.
- Changed: Keepers record why they stopped; the guard records restores when the module is disabled; stop events are skipped during reboot and shutdown to keep the log clean.
- Changed: The heat guard records a late application once, notes why it stopped, and no longer writes a cool-down line for a hot period that lowered nothing.

## v2.3.4 (234)

- New: Heat guard (experimental, off by default) lowers the big-core CPU cap and the refresh rate while the battery is hot, then restores both after cool-down. Applied limits are also put back when the keeper stops, on reboot, when the module is disabled, or on uninstall.
- New: `rr_hold` (1–5 s, default 2 s) replaces the fixed 2 s idle delay of the touch refresh keeper.
- New: Recent activity on Home lists keeper actions, including CPU cap, charge limit, cache clean, calibration, screen-off, F2FS, dex2oat, and manual cache/RAM actions. It refreshes automatically when Home opens or becomes visible again, and the manual Refresh button is gone.
- Changed: the existing tuning lists now include scheduler RT clamp, quiet-kernel entries, RAM compaction and page-cluster, more props, an extra GMS freeze component, and four more Dropbox tags. WebUI descriptions list the new entries.
- Changed: `joyose_off` moved to the experimental risk group.
- Fixed: invalid battery temperatures such as `-`, `--`, and `1-2` are rejected, so a hot CPU cap is not kept when the temperature cannot be read.
- Fixed: with Adaptive refresh rate on, the heat guard also lowers `min_refresh_rate` when it is above the heat cap and restores it after cool-down.
- Fixed: WebUI no longer downgrades `cfg_ver` when loading or importing a config from a newer build.
- Fixed: "Battery hot" is logged only when a limit was actually lowered, and the cool-down log no longer ends with an empty detail.
- Fixed: Wi-Fi pause and failure logs use titles that match the event, and module status only reports "heat guard running" when the keeper is applied or partial.

## v2.3.3 (233)

- Changed: battery-tuned defaults for 12 numeric inputs (cpu_cap 95 to 88, gpu_idle_timer 64 to 20, walt_hispeed_load 95 to 99, walt_up_rate 1000 to 5000, bg_uclamp 30 to 25, soff_cpu 60 to 30, soff_radio_min 15 to 5, soff_data_min 10 to 5, vm_writeback 3000 to 6000, vm_stat_interval 10 to 60, vm_dirty_bg 10 to 20, vm_dirty 30 to 40). Feature switches and levels are unchanged.
- New: adaptive refresh rate uses the panel's highest Hz while active and lowest Hz while idle (1 Hz on LTPO), with manual overrides and a 90/30 fallback.
- Changed: updating the module applies the new battery defaults only where the value is still the old default, so user changes are kept (cfg_ver 4).
- Fixed: Location restore returns the saved location_mode even when Location is already on, and the Wi-Fi scan-off and Doze writes are verified by reading them back.
- WebUI: Source code link added after Telegram, and the soff_radio and scan_off descriptions match the module.

## v2.3.2 (232)

- Fixed: Mobile data and NFC off during screen-off is more reliable now: call detection checks every SIM slot, tethering is detected from the current state instead of the event log, NFC "turning" is handled while restoring, and radios are saved before switching with failed switches undone.
- WebUI: the Mono theme title is bold.

## v2.3.1 (231)

- WebUI: the Mono theme status pills are neutral now, the applied state uses the normal text colour, and the partial state uses a dashed outline. Added matching warning/ok state colours for the Mono theme.
- WebUI: the Extra block I/O tuning card now opens its details panel, so "What it changes" is visible.
- WebUI: Clean cache and Clean RAM now use the primary button style.

## v2.3.0 (230)

- New: WebUI Mono theme. Appearance > Mono theme switches to a neutral black and white look with the system font, rounded cards and lists. The Colors option is disabled while Mono is on. Design inspired by Duck ToolBox by Eltavine (MIT).
- New: Mobile data and NFC off during screen-off (off by default). After the configured delay, mobile data and NFC are switched off while the screen is off and come back when it turns on. It waits during calls, audio playback and tethering.
- WebUI: the Allow deep CPU sleep card now opens its details panel, so Last boot and What it changes are visible.

## v2.2.6 (226)

- Fixed: the F2FS GC wake-lock timeout overflowed mksh's 32-bit arithmetic and became negative, so the kernel rejected it. The timeout is now written correctly.
- Fixed: Location could stay off after the screen turned on when the ROM ignored the location command but accepted the `location_mode` fallback. The old mode is now restored immediately if the switch cannot be completed, instead of leaving Location off without a restore record.
- Fixed: Create bug report reported "Report failed" after saving when `boot.log` did not exist yet.
- Fixed: Auto optimize apps treated battery temperatures below 0 °C as unreadable and stopped with "too warm".
- Fixed: the Max battery preset description claimed that Bluetooth was turned off; the preset only turns Location off. The Bluetooth option now also mentions that a smartwatch or fitness band loses its connection while Bluetooth is off.
- Fixed: `uninstall.sh` could not find the module files when started as `sh uninstall.sh` from inside the module directory.
- Changed: the Max battery preset now also sets the Little-core frequency cap to 80%.

## v2.2.5 (225)

- Fixed: ZRAM keeps priority -2 when possible. The module tries `swapon -p -2`, checks the live value in `/proc/swaps`, and falls back to the kernel default; the status names the swap that already holds -2 instead of claiming it.
- Fixed: the background-app compaction check no longer overflows on large-RAM devices, and battery calibration skips an unreadable temperature instead of calculating with it.
- Fixed: GMS Doze reports off/failed when its whitelist cannot be restored, and a manual app optimization run releases its wake lock after 12 hours at most.
- Fixed: Runtime power detects input devices correctly when only one input glob matches; the RAM optimizer status no longer claims ZRAM tuning.
- Fixed: Keep Wi-Fi on counts every attempt for its limiter, but only reports a re-enable when Wi-Fi is really on.
- WebUI: Home stats use tabular monospace numbers, and the cache details describe the real measured paths and keep-list behavior.

## v2.2.4 (224)

- WebUI: every feature description rewritten in plain wording. Each card says in one line what the feature does, what it changes and what happens when the ROM does not support it. Section titles use "and" instead of "&".
- WebUI: the Home cards have real titles again ("Battery health", "Top battery use"). The repeated "Battery check" / "Check battery" wording is gone.
- WebUI: the More tab is now called Extras (layers icon).
- WebUI: the preset cards (Recommended, Max battery, Cool gaming, Kernel only, All off) have a detail button that lists exactly what the preset switches on and what it leaves alone.
- WebUI: the repeated intro line above the detail panels is removed and empty detail panels are no longer shown.
- WebUI: plain text instead of marketing wording ("Calmer", "Silence", "Lighter", "Deep", "Runtime power" are gone), minimum 13 px body text, 44 px tap targets, one status pill and one tag per row, clearer hero stats, a solid title and role-based corner radii.
- WebUI: the dialog keeps the focus inside, Escape closes it, the Android back button closes the open dialog instead of leaving the WebUI, the switch thumb is centered in the off position, keyboard rows work and the snackbar is announced.
- WebUI: a failed command is reported as an error. Battery check, Top battery use, Idle drain, Clean cache, the app-optimization status and the sensor refresh no longer show an empty result when the command fails; dumpsys batterystats gets a 25 s timeout.
- WebUI: the battery health words of dumpsys battery (GOOD, Over voltage, ...) are shown instead of an empty field.
- Fixed: the wake-lock rows of Top battery use show the app again. The id was read with the trailing colon, so every wake lock was listed as "isolated / other process".
- Fixed: Top battery use no longer mixes up work-profile apps with the apps of user 0.
- Fixed: the app cache size is measured for every user (clones, work profile), so the result, the minimum size limit and the notification are right. Hidden files are no longer lost when an interrupted cache folder is restored.
- Fixed: Location and Bluetooth off keeps a radio that could not be put back in its list and tries again at the next screen-on or boot. In airplane mode the Bluetooth entry is kept for later.
- Fixed: the app optimization (dex2oat) stops when the battery level, the free space or the temperature cannot be read, instead of running without any limit.
- Fixed: the screen-off keeper no longer counts a value it could not write, and a value it could not put back is retried later. Keep Wi-Fi on only counts as re-enabled when Wi-Fi is really on.
- Fixed: the adaptive refresh rate keeper reads the rate back (a refused write is retried), notices a disabled module within a minute instead of up to ten, and stops when the event filter dies.
- Fixed: the F2FS GC marker is kept when the device cannot be reached, so gc_urgent cannot stay at 1.
- Fixed: the RAM optimizer really restores the lmkd props (ro.lmk.*) when the switch goes off or the module is removed.
- Fixed: the deep log cleanup is only reported as applied when something was really turned off.
- Fixed: the VM tuning status says "stock" instead of "writeback 0s" (0 = keep the stock value), and GMS Doze shows Partial instead of Applied when GMS is still in the system Doze whitelist.
- Fixed: the post-fs-data marker is only accepted when it holds this boot's id, so a leftover marker no longer makes the module apply the previous boot's config.
- Fixed: the log timestamps use Android's own timezone (persist.sys.timezone) instead of the zone of the root shell.
- Fixed: Scheduler and governor tuning no longer overwrites hispeed_load and up_rate_limit while the less aggressive CPU governor owns them.
- Fixed: Fewer background jobs keeps the JobScheduler keys that took effect (Partial) instead of putting every key back and reporting Unsupported.
- Changed: the README no longer lists the removed "charge hold" feature, and the Specter credit is gone.


## v2.2.3 (223)

- Restore: standby bucket records saved as 5 (EXEMPTED) are restored as Active again. `am set-standby-bucket` never accepted "exempted" (only ac/wo/fr/ra/re/ne or a number, and the server rejects values below Active), so every value-5 record failed, was kept, and blocked --purge forever while the uninstall guard retried it on every boot. As Active the restore succeeds (the server simply ignores it while the app stays exempted), so the record is dropped and uninstall purge proceeds.
- Boot: when the root manager re-runs post-fs-data while the module is flashing (system already up), it now exits immediately. The re-run used to wipe boot.log, inflate the boot-try counter towards a false SAFE MODE, and consume the pending battery-calibration delete. Real boots are unaffected.

## v2.2.2 (222)

- Restore: Freeze safe GMS components records are no longer dropped as "package gone". The host package of the component is now checked, so pm enable runs and the components are re-enabled.
- Restore: apps that were in the Exempted standby bucket (5) are put back in Exempted on Android 12+ (Active on older), instead of Active.
- Standby bucket: Restricted is now used only on Android 12+ (API 31). Android 11 uses Rare, so the write no longer fails silently.
- Charge limit: uninstall and the disable guard only reset night_charging when HyperCool set it. A value set by the ROM is left alone.
- Standby bucket: word forms returned by am get-standby-bucket (e.g. "exempted") are now mapped to numbers, so the original bucket is recorded correctly and Exempted apps are not moved to Rare/Restricted.
- Boot: when the root manager skips the post-fs-data stage, service.sh now detects it (per-boot id marker), re-applies log.tag, debug/x props, reports honest statuses, and uses the latest saved config instead of the previous boot's snapshot.

## v2.2.1 (221)

- Restore: records for packages that are no longer installed are dropped, so uninstall purge no longer retries forever. Skipped while PackageManager is not ready, so no record is lost.
- Charge limit off: only resets night_charging when HyperCool set it; the ROM's own value is left alone.
- App bucket: now skips the same protected apps as Block background apps.
- Protected <-> Blocked: moving an app between the lists in one apply no longer undoes the change.

## v2.2 (220)

- Fixed: a restore that fails no longer loses the backup record. The original ROM value is kept for a retry, and uninstall only purges the backup after every restore succeeds
- Fixed: uninstall keeps the guard until restore succeeds; if the background restore fails or is interrupted, the guard retries on the next boot. A reinstall during the guard's 180 s grace period is left alone
- Fixed: App bucket now protects accessibility services, notification listeners and always-on VPN apps, the same apps Block background apps already protects
- Fixed: Protected apps records and restores the standby bucket and inactive state when the switch is turned off
- Fixed: turning Charge limit off writes `night_charging=0` before stopping the keeper, and the keeper stop waits for the process to exit
- Fixed: Big-core CPU cap now works on kernels that expose only one cpufreq policy
- Fixed: JobScheduler batching is reported applied only when every wanted key took its value; a partial write is restored
- Fixed: the screen-off CPU cap no longer skips every cluster when two clusters share the same maximum frequency
- Fixed: the GMS Doze sysconfig overlay uses the module root `product` and `system_ext` directories, so the override is mounted on KernelSU/Magisk
- Fixed: existing configs gain keys containing digits (the F2FS GC settings) on upgrade; the WebUI save count matches
- Fixed: battery temperature parsers reject malformed values such as `4-5`
- Fixed: safe mode counts a boot that reaches the end of the apply as good, even when boot_completed was slow
- Changed: banner artwork updated

## v2.1.1 (211)

- Fixed: the RAM optimizer no longer disables Xiaomi's perfmgr (`/sys/module/perfmgr/parameters/perfmgr_enable`). perfmgr is a GPU/frame boost framework, not a memory-reclaim one: the write added no RAM, was not restored when the switch was turned off (only a reboot brought it back), and was the only perfmgr parameter HyperCool changed. The VM, LMK and other vendor reclaim writes stay.
- Changed: the RAM optimizer details no longer list perfmgr under vendor reclaim frameworks.

## v2.1 (210)

- New: WebUI redesign: dark violet palette, separate rounded cards, flat top bar, floating bottom navigation with a tonal active tab
- New: Appearance in Tools: Dark theme (Standard, AMOLED, Light, Follow system) and Colors (System Dynamic from the wallpaper, HyperCool Violet, 9 color presets)
- Changed: the HyperCool title in the header keeps its color gradient, as in v2.0.1
- New: Experimental features are collected in a red "Experimental" zone at the bottom of their page (red title, red icons and switches)
- Changed: the labels KERNEL, SYSTEM, XIAOMI, SAFE, MODERATE, EXPERIMENTAL and the status labels (Applied, Partial, Failed) are now soft tonal pills instead of bright outlines
- Fixed: false "Applied" status. Protected apps and Block background apps now check that the background permission really changed; Debloat, Disable apps and Joyose count an app only if it is really disabled; GMS Doze, Smart Pixels and Adaptive refresh rate show Partial or Failed when they could not be confirmed; log and debug props show Failed when no prop was accepted
- Changed: Quick presets Max battery and Cool gaming now also switch on auto F2FS GC, auto dex2oat and runtime power (Max battery also fewer background jobs and Location/Bluetooth off during long screen-off). Keep Wi-Fi on, Charge limit, Adaptive refresh rate, ZRAM, Multitasking and Compact background apps are left as you set them when a preset does not mention them
- New: Appearance > Blur toolbar (on by default): frosted glass effect on the header and the bottom bar
- Changed: the header has rounded bottom corners, and the bottom bar no longer has an outline
- Changed: banner: the version pill is removed so the artwork can never show a stale version, and the remaining text lines up with the subtitle

## v2.0.1 (201)

- Fix: Keep Wi-Fi on while the screen is off could turn Wi-Fi back on while the screen was on (a screen event replayed at start, or a panel brightness node that stays 0). It now asks the power service and only acts when the screen is really off; the screen-on state clears the intent
- Fix: Compact background apps counted every compaction as failed because it looked for the wrong output text ("Finished compacting"); Android prints "Finished some compaction for <pid>". The state file now shows the real count
- Fix: Location and Bluetooth off during long screen-off: `svc bluetooth` no longer exists on Android 13+, so Bluetooth was never switched off. It now uses `cmd bluetooth_manager` first, with `svc bluetooth` as the fallback for older ROMs

## v2.0 (200)

- New: Auto clean app cache every 1 to 7 days (was daily only)
- New: Keep cache of chosen apps (skipped by the auto clean and Clean now; good for games so they do not load shaders again)
- New: CPU keeper. When a big-core cap, a little-core cap or Park prime core is on, a tiny keeper checks every 30 s (only while the phone is awake) and puts them back if the ROM undid them. It gives up for 10 minutes if the ROM undoes them 5 times in 10 minutes. No new setting
- Fix: Park prime core no longer stops at "core_ctl is disabled": it switches core_ctl on for that cluster until the next reboot, checks that the core is really parked (reports Unsupported otherwise) and locks the core_ctl nodes so the ROM cannot undo it
- New: Little-core frequency cap (50-99%, default off, with its own Lock switch)
- New: Optimize apps (dex2oat) in More: compiles all apps, system apps included, with progress in percent, app count and the names being compiled. Modes Speed (default), Speed-profile, Everything, Reset to default. Optimize all apps or only the apps you pick. Pauses at 48°C battery (continues at 47°C), stops at 15% battery without charger or under 1 GB free storage. Runs once, nothing changes at boot
- Fix: Park prime core status now reads "parked (paused via core_ctl, stays online at minimum frequency N MHz)".
- New: Fewer background jobs (More > Extra power saving, Off / Balanced / Strong): JobScheduler waits for more jobs and up to 1-2 hours, so background work runs in fewer batches. Only the settings this Android lists in dumpsys jobscheduler are written, and they are read back; if not taken they are put back and it says Unsupported.
- New: Compact background apps (More > RAM, off by default): about 90 s after the screen goes off, when free RAM is under 30%, background apps get their memory compacted (cmd activity compact, not closed), at most every 20 min. Runs in the screen-off keeper (no extra process) and stops when the screen turns on. Frees RAM, does not save battery.
- New: Keep Wi-Fi on while the screen is off (Battery drain, off by default): if the ROM switches Wi-Fi off with the screen off, it is turned on again, seen at once through Wi-Fi link events (plus a 60 s timer). Wi-Fi you switch off yourself stays off. Shares the screen-off keeper.
- New: Location and Bluetooth off during long screen-off (Battery drain, off by default): after the screen has been off for 5 to 120 min (default 15), Location is switched off and comes back right when the screen turns on. Bluetooth can be switched off the same way (extra option; skipped while audio plays or an audio device is connected, best effort). Location alarms, Find My Device and navigation with the screen off get no position meanwhile. Runs in the same screen-off keeper, nothing is polled.
- New: Safe mode. If three boots in a row do not finish, HyperCool switches itself off for the next boot (the module description says so) and the ROM stays as it is; turn it on again in the manager when you want.
- New: F2FS garbage collection (More > Storage, off by default): when the screen has been off 10 min and the reclaimable space (F2FS "unusable") is at least 1 to 15 GB (default 4), it runs the same gc_urgent garbage collection as Android idle maintenance for up to 7 min, at most once a week. No charger needed (30% battery when not charging); battery under 40 C to start, stops at 45 C (adjustable), under 20% battery or when the screen turns on. Optional weekly fstrim; a notification shows the result; pauses 7 days if two runs free almost nothing. Needs /data on F2FS with the gc_urgent node. Not tested on a device yet.
- New: Auto optimize apps (More > Storage, off by default): once a week, after the screen has been off 10 min, all apps (system apps included) are compiled in the background with the same script as the Optimize apps card: mode of your choice (speed-profile by default, or speed / everything), one app at a time, never a force recompile (apps that are already optimized are skipped). No charger needed (40% battery when not charging); starts under 40 C, stops at 45 C, under 15% battery, under 1 GB free storage or when the screen turns on (the apps now compiling finish). A run you start by hand counts as this week's run and is never stopped by it. Notification with the result (can be turned off). Runs in the screen-off keeper.
- New: Top battery use (Home): shows which apps and system parts used the most battery since the last charge, with filters for user apps, system apps and hardware. Read only; uses `dumpsys batterystats` (mAh estimate) and falls back to wake lock time when the ROM has no estimate.
- Change: Home shows Battery health in mAh (full-charge capacity, with the % of design capacity) instead of the battery level, and the device name is bigger, bold, with a capital codename (POCO F5 (Marble)).

## v1.9 (190)

- New: Adaptive refresh rate (high rate only while touching / pressing a button, low rate 2 s after the last touch; screen changes stay at the low rate, HyperOS supported)
- New: Limit background location (1 / 2 / 4 h for apps in the background)
- New: Boot notification when HyperCool has finished applying
- New: Bug report in Tools (device info, last boot result, settings and boot log in one file)
- New: Runtime power for idle devices (USB / I2C / SPI power down when idle, touch / audio / charger chips skipped, default off)
- New: Custom quick preset (save your own settings, load them with one tap)
- New: Battery calibration on Home (guided full cycle with notifications, Charge limit pauses, optional batterystats.bin delete)
- New: Cache clean notification (after the auto clean and after Clean now, can be turned off)
- WebUI: swipe left/right to change tabs, Support moved to Tools, smaller Battery check text
- Idle drain counts from the last unplug (like other battery apps) and resets while charging
- Refresh rate options list only the rates your screen supports
- Idle drain shows after a 1% drop with the screen off (was 2% and 1 h)
- Quick presets no longer change the notification switches
- Removed: Multi-Gen LRU option

## v1.8 (180)

- New: ZRAM size (2-8 GB or custom up to 12 GB), compression algorithm, priority -2
- New: Dim screen on Battery Saver (90-60% brightness, Android's own Battery Saver setting)
- New: Smart Pixels switch for ROMs that have it (crDroid, Resurrection Remix...)
- Screen-off profile keeper waits for screen events instead of checking every 2-3 s; AOD now counts as screen off
- Balanced system defaults: touch/GPU boosts off (Qualcomm and MediaTek), new option to unlock bus/DDR limits (default off)
- New: feature search next to the module status
- Fix: ZRAM swapoff on ROMs that list zram as /dev/block/zram0
- Fix: ZRAM sizes above 2 GB
- ZRAM is set right after boot and checked again later in case the ROM changes it; works even when zram is already in use
- Fix: Screen-off profile could put back a temporary thermal CPU limit after the screen turned on
- Fix: screen-off keeper ran dumpsys every 2-3 s on phones without a backlight node (now every 10 s, only when screen events are missing)
- Fix: haptics/vibration stopped working on some devices (vibrator HAL no longer moved to the background group)
- Fix: Battery Saver no longer turns vibration off (silent mode, haptics); new switch in Stronger Battery Saver if you want it off
- Fix: Idle drain read too low on some ROMs; now uses the % drained with the screen off (or 1% screen-off steps), like other battery apps
- Description: "Device: Qualcomm | MediaTek", shorter text
- Shorter WebUI texts, README rewritten
- License: GPL-3.0-or-later

## v1.7 (170)

- New: Disable apps
- New: Adaptive screen-off power profile
- New: GPU frequency cap with your own GPU table and lock
- New: Balanced system defaults, common kernel tuning, keep EAS on
- New: Idle drain and Battery check on Home
- Background apps on little cores can also move log daemons
- Calmer CPU governor: WALT task util 80/65
- Analytics & ad packages now a fixed list only
- Cache clean time in 24h format

## v1.6 (160)

- MediaTek support for the kernel features
- Lock option for the big-core cap
- Support links, Telegram in About
- Disable guard: ROM changes restored when the module is disabled

## v1.5 (150)

- Kernel power-saving switches, lighter background memory work
- Real chip name in the installer
- Live check for the big-core cap

## v1.4 (140)

- Block apps in background
- Import backup (file or paste)
- Presets for every feature, safer defaults

## v1.3 (130)

- Auto clean app cache (daily) with App cache card

## v1.2 (120)

- Bug fixes: More lists on mksh, GMS Doze off by default, safer RAM and log options, uninstall fixes

## v1.1 (110)

- New More tab with extra kernel, RAM, GMS and logging options
- Clean RAM now, clean junk files now

## v1.0 (100)

- First release
