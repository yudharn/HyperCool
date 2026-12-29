// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Yudharn
// HyperCool WebUI: What's new, per version
var HC = window.HC || (window.HC = {});
(function () {
  'use strict';
  HC.NEWS = {
    '2.3.7': [
      ['Background app hibernation', 'User apps and preinstalled apps with launcher icons can now be stopped a few minutes after the screen turns off. Charging, protected, in-use, alarm-clock, and system-critical apps are skipped.'],
      ['Android background work', 'Background apps on little cores now also limits Android\'s own background work (sync, backup, media scan).'],
      ['Faster network connections', 'The new name of Network stack tuning. The TCP part of Common kernel tuning moved here. It is made for speed, not battery.']
    ],
    '2.4.0': [
      ['Hibernate background apps', 'Off by default. After a few minutes with the screen off, background apps, including eligible preinstalled apps, can be stopped. Charging, protected, in-use, alarm-clock, and system-critical apps are skipped.'],
      ['Hibernate apps now', 'Run hibernation manually from Home. Choose Stop the app or Close background processes only, and review the apps and skipped counts before continuing.'],
      ['Background and network tuning', 'Android background work now has its own CPU scheduling limits, while Faster network connections includes the TCP tuning from Common kernel tuning.'],
      ['HyperCool (Glacier) colour', 'The original HyperCool accent is back in Settings, Colors.'],
      ['Clearer recent activity', 'Apps show by name, hibernation status is included, and the last measured screen-off drain stays visible until a new value is ready.'],
      ['Game battery mode', 'Off by default. Games get Android\'s battery mode with a 60 FPS cap and a lower render resolution, so they run cooler.'],
      ['Bypass Charging', 'Off by default. Charging pauses at the temperature or level you pick, or while a game is open, and the charger powers the phone instead. Kernels without a charging switch get bypass through a 0 mA charge current. Qualcomm and MediaTek.'],
      ['Battery history and temperature warning', 'Off by default. A 48 h chart of level, temperature and screen-on / screen-off drain on Home, and a notification when the battery gets too hot.'],
      ['Leftover app folders', 'A new one-shot action finds Android/data and Android/obb folders of uninstalled apps, shows them and deletes them when you confirm.'],
      ['Memory bus frequency cap', 'Off by default, Qualcomm. The RAM and system cache bus stays below its top speed for less heat under heavy load, with a lock.'],
      ['Lower screen resolution', 'Off by default. The whole screen is drawn at 90, 80 or 75% with the same sizes; the old values come back when off.'],
      ['C-state aware scheduler', 'Energy Aware Scheduler now also prefers cores that are awake or lightly asleep, on kernels that have it.'],
      ['Charge limit ~80% removed', 'The night charging limit and its keeper are gone. Use Hold the battery at in Bypass Charging instead. A limit set by an older version is released at the next boot.']
    ],
    '2.4.1': [
      ['5G off during screen-off and heat', 'Off by default, Android 12 or newer. The phone uses 4G while the screen is off or while Heat guard cools it, then goes back to 5G. Never during a call or tethering.'],
      ['Lower refresh rate for chosen apps', 'Off by default. Video, reading or map apps you pick run at 60 Hz while they are on screen, with or without Adaptive refresh rate.'],
      ['Temperature warning says why', 'The warning now names the busiest app, the GPU load, the charging power and how fast it heated up. It can also warn earlier when the battery heats up fast.']
    ],
    '2.4.2': [
      ['Bluetooth and NFC come back reliably', 'After a screen-off, Bluetooth or NFC could stay off: the restore read its save file on stdin, so a skipped entry was lost when the file was emptied. Every saved radio is put back now, also at boot, on Revert and when the module is disabled.']
    ],
    '2.5.0': [
      ['Wake lock and alarm hunters', 'Off by default. An app that keeps the phone awake for long with the screen off loses its wake lock until the screen turns on, and apps that wake the phone with alarms many times an hour are slowed down until you open them.'],
      ['Heat guard does more', 'Heat guard and Cooler charging are no longer experimental. While hot, Heat guard can also hold the busiest background apps, stop Android’s app optimizing on the charger and turn on Battery Saver when the screen is off.'],
      ['Low-battery mode and night Battery Saver', 'Off by default. Saving gets stronger in four steps as the battery runs low (Battery Saver, Data Saver, idle apps, background closed), and Battery Saver can turn on by itself at night.'],
      ['Less background drain', 'New switches: fewer alarms in Doze, Android’s background drain monitor, cleaning the not-optimized list, hibernating never-used apps, Fast Pair scanning off and slower Bluetooth scans with the screen off. Block background apps can take exact alarms away too.'],
      ['Battery health and history', 'Battery history now shows the hours spent at 40 °C and 45 °C over 7 days and the capacity measured from your charges. Battery health adds Android’s learned capacity and state of health where the ROM gives them. The screen-off drain line says how much of the time the phone really slept.'],
      ['GPU, Xiaomi boosts and kernel', 'GPU power collapse starts the GPU at its lowest level after idle, and the Xiaomi framework tweak also turns off the perfmgr boost where it exists. Less background memory work also turns off huge-page merging, Turn off kernel debug gives the trace buffer back to RAM, and Faster network connections adds MTU probing.'],
      ['HyperCool colour', 'The HyperCool colour in Settings, Colors now matches the logo (a plum accent with a pink snowflake) and sits at the top of the list.'],
      ['Quick presets', 'Now right under Recent activity. Max battery adds the new standby switches and Low-battery mode; Cool gaming gives games full GPU speed (throttling off, no GPU or bus cap) with bypass charging. Both keep your own choices for Heat guard, Night saver and the hunters.'],
      ['Easier to find your way', 'Features are grouped by what they do: Heat and charging, CPU and GPU limits, Deep sleep, Screen off, Apps, Standby drain, Battery Saver, Screen and more. Tap a group name at the top of a page to jump there. New features carry a New tag until you open them, and long explanations are shorter.'],
      ['Bug report', 'Now also has Heat guard, the wake lock and alarm hunters, Battery Saver and low-battery mode, heat hours, measured capacity and the new standby switches.'],
      ['Recent activity', 'Shows what the wake lock and alarm hunters, the busy-app hold of Heat guard, Low-battery mode and Night Battery Saver did, with app names and a Block in background button for the apps the hunters caught.'],
      ['Fixed', '“Applies after restart” no longer stays on Lower refresh rate for chosen apps (and similar options) after a restart.']
    ],
    '2.5.2': [
      ['Bypass Charging fixed', 'A real bypass is used first, then the 0 mA current limit, and only then the charger input cut. The switch that works is checked once and remembered. More phones are supported, and Xiaomi phones without a real bypass keep the battery near 0 mA. Default pause temperature is now 45 °C.'],
      ['Game list for bypass', 'Bypass Charging has its own list of games. Empty, it uses the Game battery mode list.'],
      ['Cooler charging stays at your level', 'The charge current no longer jumps above your limit after a bypass or a replug.'],
      ['Battery readings on time', 'The mA reading in the status bar refreshes on time again.']
    ],
    '2.5.5': [
      ['Bypass Charging, more reliable', 'On Xiaomi phones the bypass also works under 80% through the charging mode for navigation. A switch that slips once on a hot battery is no longer swapped for cutting the charger, also after a reboot.'],
      ['Ad services off', 'Extended telemetry block also turns off Android\'s ad services (Privacy Sandbox) on Android 13 and newer.'],
      ['Wi-Fi saves power with the screen off', 'Network standby saving keeps Android\'s Wi-Fi power saving on while the screen is off.'],
      ['Thumbnails in junk cleaning', 'Clean junk files now also clears gallery thumbnail caches. They are made again when needed.'],
      ['Less tracing', 'Disable debug and trace props also turns off Skia tracing.'],
      ['More languages', 'Besides English, the WebUI can be shown in Indonesian, Simplified Chinese, Russian, French, Spanish, Polish, Turkish, Vietnamese and Arabic (right to left): Tools, Language. Automatic follows the language of your phone.']
    ],
    '2.5.6': [
      ['Lighter defaults', 'Background apps on little cores and Faster network connections are now off by default. When you turn on Background apps on little cores, it only takes the top of the little cores\' speed. GPU power collapse uses a 64 ms idle timer (a shorter ROM timer is kept) and the stock start level. Values you set yourself are kept.'],
      ['Fewer SurfaceFlinger debug props', 'Disable debug and trace props and Extra logging props off no longer set SurfaceFlinger, composer or RenderEngine debug props. Adaptive refresh rate and Disable UI blur keep theirs.'],
      ['Sensors paused for apps', 'New in Screen off: a while after the screen goes off, apps that still listen to sensors get no sensor data until the screen turns on.'],
      ['Jobs wait for the charger', 'Fewer background jobs can also let flexible jobs wait for charging on Android 14 and newer.'],
      ['Quieter kernel', 'Reduce leftover kernel logging also stops kernel audit records and dnotify.']
    ],
    '2.5.7': [
      ['Bypass Charging, more patient', 'A switch is only dropped when the charger goes offline twice within 10 minutes, no longer after slips spread over days.'],
      ['More charging switches', 'Bypass Charging also tries more Xiaomi, Oplus and MediaTek switches. A switch is only used after the check shows it works.'],
      ['Clean release on Xiaomi', 'The Xiaomi navigation mode is let go in two steps, so charging comes back after a pause, a Revert or an uninstall.'],
      ['Bypass resumes 2 °C cooler', 'Bypass charging resumes 2 °C below the pause temperature (it was 3 °C).'],
      ['Flexible jobs reset', 'Revert, turning the module off and uninstalling also reset the flexible jobs setting.'],
      ['Lighter touch boost', 'Disable kernel touch boost is now Lighter kernel touch boost: by default it keeps the boost but cuts it to 40 ms and drops the big-core push, so the UI and the camera shutter stay quick. Off is still there.'],
      ['Quicker idle refresh rate', 'Adaptive refresh rate goes back to the idle rate 1 s after the last touch by default.'],
      ['Recommended preset', 'Background apps on little cores and Scheduler and governor tuning are on in Recommended, and an update turns them on if they were still off.']
    ],
    '2.5.8': [
      ['Stop app preloading', 'New in Standby drain, off by default: on Xiaomi HyperOS and MIUI the ROM stops preparing apps in the background before you open them. Other ROMs show Skipped.'],
      ['More logging switches off', 'Disable debug and trace props and Extra logging props off also clear more IMS, radio, Bluetooth snoop, logkit and display driver log switches.'],
      ['No mobile data in background', 'New in Protected apps, off by default. Apps you pick cannot use mobile data while they are in the background. An app you open uses data as usual, and Wi-Fi is not affected.'],
      ['Cooler charging on more phones', 'Older Snapdragon phones now use their own thermal levels. Phones without charger levels get the mA value as their charging current limit, which comes back to stock on Revert.'],
      ['More bypass switches', 'Bypass Charging also tries the charging switches of Google Pixel, wireless charging and more kernels, and the thermal levels of older Snapdragon phones as a current limit.']
    ],
    '2.5.9': [
      ['Smarter defaults', 'Fewer background jobs (Strong), Aggressive Doze (Maximum) and Adaptive refresh rate are on by default. An update turns them on if they still had the old default.'],
      ['Cooler charging only when warm', 'New option in Cooler charging: hold the current limit only from a temperature you pick, so charging slows down before Bypass Charging pauses it.'],
      ['Block apps from Top battery use', 'Top battery use now offers Block in background and No mobile data in background for the app you tap. Recent activity offers No mobile data in background too.'],
      ['Reset usage counters', 'New button on Home, under Top battery use: it clears the battery usage counters of Android, so you can compare drain from a fresh start.'],
      ['Small fixes', 'Sensors paused for apps during screen-off now skips the pause when the call or audio check cannot be read. The texts of Fewer background jobs and Reduce leftover kernel logging are clearer.']
    ],
    '2.6.0': [
      ['Apply now', 'New button in the bottom bar. Settings that can change live are applied right away, without a reboot: CPU/GPU caps, refresh rate, Heat guard, charging, the keepers and app lists. Turning a cap off restores the stock limits first.'],
      ['Extra logging props off', 'This feature now also clears MIUI/HyperOS log levels and debug switches, vendor kernel, RIL and modem logging, traced perf, StrictMode and ANR reporting.'],
      ['Small fixes', 'Adaptive refresh rate no longer drops to an auto 30 Hz idle rate that could blank the screen, the bottom bar text no longer collides with Save, and the Apply now texts are translated in every language.']
    ],
    '2.6.1': [
      ['Smart charge below 80%', 'Where the phone has the smart_chg switch (Xiaomi), Bypass Charging uses it again whenever the battery is under 80%, instead of staying on mtbf_current.'],
      ['Faster WebUI start', 'The WebUI opens faster from the root manager. Slow readings (idle drain, refresh rates, Monet) now run in the background, so you can tap around while they load, and the last idle drain shows at once.'],
      ['Android\'s own optimizer', 'Optimize apps has two new buttons: Run now starts the dexopt job Android runs by itself while idle and charging, and Clean old files removes compiled files Android no longer needs. They show only when the ROM supports them.'],
      ['Automatic dex2oat for new and updated apps', 'Off by default. After you turn it on, apps installed or updated from then on are compiled while the screen is off, one at a time, without force. It uses the same start limits as Auto optimize apps, and failed apps are not retried.'],
      ['Recent activity for automatic runs', 'The result of the new/updated apps optimization now shows in Recent activity, separate from the weekly App optimization (auto). Android\'s own optimizer (Optimize apps, Run now) also logs its result there when it finishes, fails or is stopped.']
    ],
    '2.6.2': [
      ['No more battery drain from Bluetooth bands', 'Adaptive refresh rate now listens only to the built-in touchscreen and buttons. A smart band, remote or gamepad could keep the CPU busy after it disconnected.'],
      ['Android\'s own optimizer fixes', 'Starts under 47°C and stops after two readings at 48°C, shows the real battery temperature, and Clean old files is logged in Recent activity again.']
    ]
  };
})();
