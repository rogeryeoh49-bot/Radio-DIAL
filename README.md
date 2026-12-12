<div align="center"><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a></div>

<div align="center">
  <img src="https://readme-typing-svg.demolab.com/?font=VT323&size=70&duration=5000&pause=8000&color=39FF14&background=000000&center=true&vCenter=true&width=1000&height=80&lines=BEST+RADIO+player+on+macOS" alt="Best radio player on macOS" />
</div>

> [!NOTE]
> Digital on-demand technology was supposed to destroy the monoculture, but you can still find it if you know where to look: on the stereo of the sports car you just carjacked to pull off a bank heist in the lawless world of Grand Theft Auto VI. The long-awaited return of Rockstar's shoot-'em-up video game franchise also marks the return of one of the most influential music discovery platforms in the entertainment industry.
>
> — Excerpt from Apple Music's album description for *Grand Theft Auto VI: The Album*.

<h1 align="center">Radio DIAL</h1>
<p align="center"><sub>A free, open-source player for worldwide live radio, podcasts, and On Demand on macOS.</sub></p>
<h1 align="center">No trials. No paywalls. Just radio.<br>Made for radio lovers and GTA fans.</h1>
<p align="center"><a href="https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/latest">Download for macOS</a> · <a href="docs/USER_GUIDE.md">User guide</a> · <a href="https://github.com/rogeryeoh49-bot/Radio-DIAL/releases">Releases</a></p>

<p align="center">
  <a href="assets/screenshots/product/01-radio-dial.webp"><img src="assets/screenshots/product/01-radio-dial.webp" width="100%" alt="Radio Dial for macOS and the VI Radio selector" /></a>
</p>

## Features

- **Live radio and podcasts** — Search and browse worldwide internet stations, save favorites, listen to podcasts, and record live streams on demand or on a schedule.
- **VI Radio** — Open the full-screen tuner from any app. Switch between RADIO, ON DEMAND, and VEHICLE with the keyboard and get visual and audio feedback as you tune.
- **On Demand** — Play YouTube-backed stations, search the program schedule, and keep playback going in a resizable mini player that docks at the screen edge.
- **Self Radio** — See audio activity from other apps, with artwork and track information from supported media players.
- **Vehicle and diagnostics** — Adjust supported display and keyboard lighting, Night Shift, idle sleep, screen lock, and audio output. View your Mac model, power, processor load, memory, and radio status in the HUD.
- **Personalization** — Choose a theme, browse Cover Flow or the FR-01 Receiver, and adjust blur, EQ, the sleep timer, and Resume Last Source.

## Install

The latest version of Radio DIAL requires macOS 14 or later on Apple silicon. Intel Macs can use the [compatible universal release](https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/tag/v2.3.9).

```sh
curl -fsSL https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/latest/download/install.sh | /bin/bash
```

The installer puts Radio DIAL in `~/Applications` and fetches FFmpeg if needed. The ZIP is also available on [GitHub Releases](https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/latest). The app is not notarized by Apple, so macOS may prompt on first launch.

If macOS blocks Radio DIAL on first launch because it cannot verify the developer, confirm you downloaded the ZIP from the official GitHub Release. If you moved the app to `/Applications`, run this command in Terminal, then open the app again.

```bash
xattr -dr com.apple.quarantine "/Applications/Radio Dial.app"
```

This removes the download quarantine flag from Radio DIAL only.

## Quick start

1. Open Radio DIAL, search for a station, and select it to play.
2. Press **⌘,** to open Settings and choose your preferred radio theme. **Cover Flow** is recommended.
3. Hold **⌥Q** to open VI Radio and browse stations without leaving your current app.

## What’s new in v2.4.0

**First Complete Release.** v2.4.0 brings live radio, On Demand, Self Radio, and vehicle controls together in one release. Compatible older installations receive it as a critical Sparkle update.

See the [v2.4.0 release notes](https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/tag/v2.4.0).

## Product gallery

### Tune in

<p align="center">
  <a href="assets/screenshots/product/02-fr-01-receiver.webp"><img src="assets/screenshots/product/02-fr-01-receiver.webp" width="49%" alt="FR-01 Receiver with city presets and AM/FM tuning" /></a>&thinsp;<a href="assets/screenshots/product/03-cover-flow.webp"><img src="assets/screenshots/product/03-cover-flow.webp" width="49%" alt="Cover Flow station artwork" /></a>
</p>

<p align="center">
  <a href="assets/screenshots/product/04-on-demand.webp"><img src="assets/screenshots/product/04-on-demand.webp" width="49%" alt="On Demand player and searchable program schedule" /></a>&thinsp;<a href="assets/screenshots/product/05-stations-and-podcasts.webp"><img src="assets/screenshots/product/05-stations-and-podcasts.webp" width="49%" alt="Station favorites and podcast search" /></a>
</p>

### Make it yours

<p align="center">
  <a href="assets/screenshots/product/06-self-radio.webp"><img src="assets/screenshots/product/06-self-radio.webp" width="49%" alt="Self Radio and system audio settings" /></a>&thinsp;<a href="assets/screenshots/product/07-audio-and-mini-player.webp"><img src="assets/screenshots/product/07-audio-and-mini-player.webp" width="49%" alt="Equalizer presets and the mini player spectrum" /></a>
</p>

<p align="center">
  <a href="assets/screenshots/product/08-recording-and-timers.webp"><img src="assets/screenshots/product/08-recording-and-timers.webp" width="100%" alt="Recording options and sleep timer" /></a>
</p>

<p align="center">
  <a href="assets/screenshots/product/09-themes-and-settings.webp"><img src="assets/screenshots/product/09-themes-and-settings.webp" width="49%" alt="Themes, shortcuts and VI Radio settings" /></a>&thinsp;<a href="assets/screenshots/product/10-network-integrations-and-privacy.webp"><img src="assets/screenshots/product/10-network-integrations-and-privacy.webp" width="49%" alt="Network, integrations and privacy settings" /></a>
</p>

<details>
<summary>More app screenshots</summary>

<div align="center">
  <a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/02.jpg"><img src="assets/screenshots/02.jpg" width="52.3%" align="bottom" alt="VI radio with Self Radio in the station carousel" /></a>&thinsp;<a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/03.jpg"><img src="assets/screenshots/03.jpg" width="47.1%" align="bottom" alt="Cover Flow with album artwork" /></a><br>
  <a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/04.jpg"><img src="assets/screenshots/04.jpg" width="48%" align="top" alt="FR-01 Receiver in the silver theme" /></a>&thinsp;<a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/05.jpg"><img src="assets/screenshots/05.jpg" width="51.4%" align="top" alt="Radio DIAL station browser and visualizer" /></a>
</div>

</details>

## VI Radio

Hold **⌥Q** to open. Use **← / →** for stations, **↑ / ↓** for categories, and **W** for HUD pages. [VI Radio guide](docs/VI_RADIO.md)

<p align="center"><a href="assets/screenshots/vi-radio-hud.webp"><img src="assets/screenshots/vi-radio-hud.webp" width="100%" alt="VI radio full-screen selector with HUD"></a></p>

![VI radio keyboard controls: Option + Q opens the selector; grave, Tab and left/right arrows browse stations; W cycles HUD pages; up/down arrows switch categories.](assets/keyboard-controls.svg)

## Global availability

Live radio availability can vary by station and network. If a station fails to play, try another station to determine whether the issue is isolated to a single stream.

VI Radio's ON DEMAND currently uses YouTube as an audio source, which may not be directly accessible in some regions.

I am reaching out to content creators in different regions and exploring support for additional audio sources, with the goal of making Radio DIAL accessible to radio lovers and GTA fans everywhere.

## Docs and license

Usage sharing defaults to on when no preference exists. Turn it off in **Settings → Privacy**. An explicit off setting carries over on upgrade. [Privacy details](docs/PRIVACY.md)

[Build from source](docs/BUILD.md) · [Release process](docs/RELEASING.md) · [Self Radio implementation](SELF_RADIO.md) · [Report an issue](https://github.com/rogeryeoh49-bot/Radio-DIAL/issues)

Source code is under the [MIT License](LICENSE). The bundled [Barlow](Resources/Barlow-OFL.txt) and [Punctum](Resources/Punctum-OFL.txt) fonts use the SIL OFL. Third-party media and branding retain their respective rights.
