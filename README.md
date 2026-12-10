<h1 align="center">HyperCool - Heat & Battery Fix</h1>

<p align="center">
  <img src="docs/hypercool-poster.jpg" alt="HyperCool: a cooler phone, a longer battery, one clean WebUI" />
</p>

<p align="center">
  <a href="https://github.com/yudharn/HyperCool/releases/latest"><img alt="Latest release" src="docs/badges/release.svg"></a>
  <a href="https://github.com/yudharn/HyperCool/releases"><img alt="Downloads" src="docs/badges/downloads.svg"></a>
  <img alt="Android 11+" src="docs/badges/android.svg" />
  <a href="https://github.com/yudharn/HyperCool/stargazers"><img alt="Stars" src="docs/badges/stars.svg"></a>
</p>

<p align="center">
  KernelSU / Magisk module for Qualcomm and MediaTek phones.<br>
  Less heat while you game and charge, less drain while the screen is off.
</p>

<p align="center">
  <img src="docs/hypercool-showcase.gif" alt="HyperCool WebUI showcase" width="100%" />
</p>

HyperCool is built for battery life, not peak performance. Everything is set in the WebUI, one switch per feature, and applied at the next boot. Turning a feature off, Revert or uninstalling puts the original values back. Features your phone does not support are skipped, and only a few small keepers run in the background, only for the features you turn on.

## Install
1. Download the zip from [Releases](https://github.com/yudharn/HyperCool/releases/latest).
2. Flash it in KernelSU, KernelSU Next, APatch or Magisk, then reboot.
3. Open the WebUI (Magisk: through MMRL or KsuWebUI), pick a Quick preset or your own switches, Save and reboot.

Updates show up in the root manager through `update.json`. Changes per version: [CHANGELOG.md](CHANGELOG.md).

## Features

**Heat and charging**
- Heat guard: lower big-core limit and refresh rate while the battery is hot; can also hold the busiest background apps, stop app optimizing on the charger and turn on Battery Saver with the screen off
- Bypass Charging when hot, at a level or while gaming (Qualcomm and MediaTek), with more charging switches including Google Pixel and wireless charging
- Cooler charging with a current limit, also on older Snapdragon thermal levels and phones without charger levels, and only from a battery temperature you pick
- Battery temperature warning that names the busiest app
- Game battery mode: Android Game Mode with your own FPS cap and render resolution

**CPU and GPU**
- Big / little core, GPU and memory bus caps (with lock), GPU power collapse
- Calmer CPU governor (WALT / schedutil), lighter touch boost, background apps on little cores, prime core parking (Qualcomm)
- CPU keeper puts the caps back when the ROM undoes them

**Screen off**
- Deep CPU sleep, UFS power saving
- Keep Wi-Fi on; Location / Bluetooth, mobile data / NFC and 5G off after a few minutes (back at screen-on)
- Sensors paused for apps during screen-off
- Hibernate background apps a few minutes after screen-off (protected, default and in-use apps skipped)
- Wake lock hunter and alarm hunter
- F2FS cleanup and app optimization once a week

**Apps**
- Keep important apps alive, restrict other user apps
- Block apps in the background (exact alarms too, if you want), disable apps, hibernate never-used apps
- No mobile data in the background for chosen apps (Android's own Background data switch; open apps and Wi-Fi are not affected); the same button is offered in Top battery use and Recent activity

**Standby drain**
- Cached app freezer, aggressive Doze, fewer alarms in Doze, GMS Doze, App Standby, Android's drain monitor, clean the not-optimized list
- Wi-Fi / Bluetooth scanning off, Fast Pair off, slower screen-off Bluetooth scans, limited background location
- Stop app preloading on Xiaomi HyperOS / MIUI (prestart, preload, precache, smart cache, dex and startup-class preload)
- Less stats, logging and telemetry; analytics, ad packages and Joyose off
- More IMS, radio, Bluetooth snoop, logkit and display driver log switches off with the debug props

**Battery Saver and screen**
- Stronger Battery Saver with auto level, night Battery Saver, staged low-battery mode, screen dimming
- Refresh rate cap, adaptive refresh rate, lower rate for chosen apps, Smart Pixels, animation scale, lower resolution

**Extras**
- Scheduler, I/O and kernel tuning, balanced system defaults, MiGT / Metis / perfmgr off
- RAM optimizer, multitasking profile, ZRAM size and compression
- Faster network connections (TCP / BBR, for speed rather than battery)
- Flexible jobs prefer to run while charging and on a battery that is not low (Android 14+)
- Auto app cache clean, fewer background jobs, compact background apps when RAM is low

**Home**
- Quick presets: Recommended, Max battery, Cool gaming, Custom
- Recent activity, keeper status, search
- Battery check, battery history, idle drain, top battery use (with Block in background and No mobile data in background), reset battery usage counters, wake sources, CPU use now, battery calibration
- WebUI in English, Indonesian, Simplified Chinese, Russian, French, Spanish, Polish, Turkish, Vietnamese and Arabic
- Bug report in one tap

## Screenshots

<table align="center">
  <tr>
    <td align="center" valign="top" width="25%">
      <img src="docs/screenshots/v2.5.0/home.jpg" alt="Home" width="200" /><br />
      <b>Home</b>
    </td>
    <td align="center" valign="top" width="25%">
      <img src="docs/screenshots/v2.5.0/quick-presets.jpg" alt="Quick presets" width="200" /><br />
      <b>Quick presets</b>
    </td>
    <td align="center" valign="top" width="25%">
      <img src="docs/screenshots/v2.5.0/heat-charging.jpg" alt="Heat and charging" width="200" /><br />
      <b>Charging</b>
    </td>
    <td align="center" valign="top" width="25%">
      <img src="docs/screenshots/v2.5.0/cpu-gpu.jpg" alt="CPU and GPU limits" width="200" /><br />
      <b>CPU and GPU</b>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="25%">
      <img src="docs/screenshots/v2.5.0/battery-health.jpg" alt="Battery health" width="200" /><br />
      <b>Battery health</b>
    </td>
    <td align="center" valign="top" width="25%">
      <img src="docs/screenshots/v2.5.0/storage-cache.jpg" alt="Storage and app cache" width="200" /><br />
      <b>Storage</b>
    </td>
    <td align="center" valign="top" width="25%">
      <img src="docs/screenshots/v2.5.0/app-cache.jpg" alt="App cache and optimize apps" width="200" /><br />
      <b>App cache</b>
    </td>
    <td align="center" valign="top" width="25%">
      <img src="docs/screenshots/v2.5.0/apps.jpg" alt="Protected and blocked apps" width="200" /><br />
      <b>Apps</b>
    </td>
  </tr>
</table>

## Requirements
- Android 11+
- KernelSU, KernelSU Next or APatch (Magisk: open the WebUI with MMRL or KsuWebUI)
- Qualcomm or MediaTek SoC, any ROM

## Files
- `/data/adb/hypercool/config.conf` settings
- `/data/adb/hypercool/status.conf` last boot result
- `/data/adb/hypercool/boot.log` boot log
- `sh /data/adb/hypercool/restore.sh --all` puts every system change back by hand

## Credits
- Frosty by Drsexo (GPL-3.0): GMS component list and log cleanup commands
- Power Saver Pro by @ShastikXD & @TempMeow (some code by @kveld9)
- Hyper Optimize by Tatsh: kernel and Xiaomi quiet-down lists
- Xtreme Battery Saver (DethByte64), Universal GMS Doze, sysconfig-patcher
- WebUI Mono theme: design inspired by Duck ToolBox by Eltavine (MIT)
- WebUI reference: Specter by @dpejoh1

## Support

> [!NOTE]
> If HyperCool is useful to you, Donations help keep updates coming:
>
> <a href="https://ko-fi.com/yudharn"><img src="https://ko-fi.com/img/githubbutton_sm.svg" alt="Support me on Ko-fi"></a>

Other ways to support: [SociaBuzz](https://sociabuzz.com/yudharn) · [QRIS](https://t.me/ArchivesModules/1476)

<a href="https://t.me/ModuleArchives"><img src="docs/badges/telegram.svg" alt="Telegram channel" height="30"></a>

## Disclaimer
HyperCool changes kernel and system settings. Use it at your own risk; the author is not responsible
for bootloops, data loss or damage. Make a backup first, and turn features off one by one if something
misbehaves. Provided without any warranty (see the GPL).

## License
GPL-3.0-or-later. Copyright (C) 2026 Yudharn. See [LICENSE](LICENSE).
Modified versions must stay GPL-3.0, keep the source open and keep this copyright notice.
Google Sans font: SIL Open Font License (`webroot/GoogleSans-OFL.txt`).
