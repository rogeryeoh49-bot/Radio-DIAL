<div align="center">
  <img src="https://readme-typing-svg.demolab.com/?font=VT323&size=56&duration=5000&pause=8000&color=39FF14&background=000000&center=true&vCenter=true&width=1000&height=84&lines=%E6%9C%80%E9%A1%B6%E7%9A%84macOS%E7%94%B5%E5%8F%B0%E6%92%AD%E6%94%BE%E5%99%A8" alt="最顶的 macOS 电台播放器" />
</div>

> [!NOTE]
> 流媒体与算法推荐本该终结大众文化的“同频时代”，但在一些人们心照不宣的地方，你依然能撞见全球乐迷共听一首歌的盛况。踏入“侠盗猎车手”的狂放世界，也许你刚劫来一辆跑车、一脚油门冲进霓虹夜色，车载音响里便恰巧炸响一首众人热议的当红金曲。Rockstar旗下这一久候多年的开放世界巨制系列终于在 2026 年冬迎来新作，而它的上线，也宣告着游戏产业中最独特的“音乐发现平台”之一强势回归—在现实中，传统调频广播也许举步维艰，但在《GTA》世界里，车载电台从未褪色，反而成了整座城市最鲜活的脉搏。
>
> —— 摘自 Apple Music《Grand Theft Auto VI: The Album》专辑简介

<h1 align="center">Radio DIAL</h1>
<p align="center"><sub>免费开源的 macOS 播放器。听全球直播电台和播客，也可以用 VI Radio 的全屏界面切台、点播和查看 Mac 状态。</sub></p>
<h1 align="center">不试用，无付费，纯粹的电台。<br>为电台爱好者与 GTA 粉丝而打造。</h1>
<p align="center"><a href="https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/latest">下载 macOS 版</a> · <a href="docs/USER_GUIDE.md#中文">使用指南</a> · <a href="https://github.com/rogeryeoh49-bot/Radio-DIAL/releases">历史版本</a></p>


## ⚠️ 中国大陆用户请注意：网络说明与 B 站音源接入计划

> [!IMPORTANT]
> **目前，VI Radio 的 ON DEMAND 电台使用 YouTube 音源，在中国大陆部分网络环境下可能无法直接播放。**
>
> **我正在与 B 站 UP 主 [@Owluna](https://space.bilibili.com/70589700?spm_id_from=333.40164.0.0) 沟通，计划将 B 站视频音源接入 GTA VI 风格的电台。**
>
> 敬请期待！希望不久后，中国大陆用户也能自由收听 ON DEMAND 电台内容。具体上线时间以实际进展为准。
>
> **欢迎目前具备正常播放条件的用户继续体验 VI Radio 的 ON DEMAND 功能！**
>
> 部分在线电台的加载速度和播放稳定性仍取决于电台及网络环境。


## 功能

- **直播电台和播客** — 搜索全球网络电台、收藏常听的频道、播放播客，或即时和定时录制电台。
- **VI Radio** — 在当前应用上打开全屏调谐界面，用键盘切换 RADIO、ON DEMAND 和 VEHICLE，操作时有动画和音效反馈。
- **On Demand** — 播放由 YouTube 提供内容的电台，并搜索节目表。
- **Self Radio** — 识别其他应用的音频活动，并显示受支持播放器提供的曲目信息和封面。
- **车辆控制与仪表** — 调整 Mac 支持的屏幕亮度、键盘背光、Night Shift、防自动睡眠、锁屏和音频输出；在 HUD 查看机型、电源、处理器负载、内存和电台状态。
- **个性化** — 选择主题，使用 Cover Flow 或 FR-01 Receiver，调整模糊、均衡器和睡眠定时，并可在下次启动时恢复上次的播放来源。

## 安装

Radio DIAL 最新版适用于 macOS 14 及以上的 Apple 芯片（Apple silicon）Mac。Intel Mac 用户可下载[兼容的通用版本](https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/tag/v2.3.9)。

```sh
curl -fsSL https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/latest/download/install.sh | /bin/bash
```

应用安装在 `~/Applications`。如有需要，脚本会下载 FFmpeg。也可从 [GitHub Releases](https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/latest) 下载 ZIP。应用未经 Apple 公证，首次打开可能出现系统提示。

如果 macOS 在首次启动时提示无法验证开发者，请先确认 ZIP 来自官方 GitHub Release。若已将应用移到 `/Applications`，可在终端运行以下命令，然后重新打开应用。

```bash
xattr -dr com.apple.quarantine "/Applications/Radio Dial.app"
```

这条命令仅移除 Radio DIAL 的下载隔离标记。

## 快速上手

1. 打开 Radio DIAL，搜索并选择电台即可播放。
2. 按下 **⌘,** 打开设置，选择自己喜欢的电台主题，推荐体验 **Cover Flow**。
3. 按住 **⌥Q** 打开 VI Radio，在当前应用中浏览电台。

## 首个完整功能版本（v2.4.0）

**首个完整功能版本。** 这一版把直播电台、On Demand、Self Radio 和车辆控制放进同一个播放器。兼容的旧版会通过 Sparkle 收到关键更新。

查看 [v2.4.0 发布说明](https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/tag/v2.4.0)。

## 产品截图

### 电台与点播

<p align="center">
  <a href="assets/screenshots/product/02-fr-01-receiver.webp"><img src="assets/screenshots/product/02-fr-01-receiver.webp" width="49%" alt="FR-01 Receiver 的城市预设和 AM/FM 调谐" /></a>&thinsp;<a href="assets/screenshots/product/03-cover-flow.webp"><img src="assets/screenshots/product/03-cover-flow.webp" width="49%" alt="Cover Flow 电台封面浏览" /></a>
</p>

<p align="center">
  <a href="assets/screenshots/product/04-on-demand.webp"><img src="assets/screenshots/product/04-on-demand.webp" width="49%" alt="On Demand 播放器和可搜索的节目表" /></a>&thinsp;<a href="assets/screenshots/product/05-stations-and-podcasts.webp"><img src="assets/screenshots/product/05-stations-and-podcasts.webp" width="49%" alt="电台收藏和播客搜索" /></a>
</p>

### 播放工具与个性化

<p align="center">
  <a href="assets/screenshots/product/06-self-radio.webp"><img src="assets/screenshots/product/06-self-radio.webp" width="49%" alt="Self Radio 和系统音频设置" /></a>&thinsp;<a href="assets/screenshots/product/07-audio-and-mini-player.webp"><img src="assets/screenshots/product/07-audio-and-mini-player.webp" width="49%" alt="均衡器预设和音频频谱" /></a>
</p>

<p align="center">
  <a href="assets/screenshots/product/08-recording-and-timers.webp"><img src="assets/screenshots/product/08-recording-and-timers.webp" width="100%" alt="录音选项和睡眠定时器" /></a>
</p>

<p align="center">
  <a href="assets/screenshots/product/09-themes-and-settings.webp"><img src="assets/screenshots/product/09-themes-and-settings.webp" width="49%" alt="主题、快捷键和 VI Radio 设置" /></a>&thinsp;<a href="assets/screenshots/product/10-network-integrations-and-privacy.webp"><img src="assets/screenshots/product/10-network-integrations-and-privacy.webp" width="49%" alt="网络、集成和隐私设置" /></a>
</p>

<details>
<summary>更多应用截图</summary>

<div align="center">
  <a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/02.jpg"><img src="assets/screenshots/02.jpg" width="52.3%" align="bottom" alt="VI Radio 的电台列表，包含 Self Radio" /></a>&thinsp;<a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/03.jpg"><img src="assets/screenshots/03.jpg" width="47.1%" align="bottom" alt="显示专辑封面的 Cover Flow" /></a><br>
  <a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/04.jpg"><img src="assets/screenshots/04.jpg" width="48%" align="top" alt="银色 FR-01 Receiver 主题" /></a>&thinsp;<a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/05.jpg"><img src="assets/screenshots/05.jpg" width="51.4%" align="top" alt="Radio DIAL 电台浏览器和音频可视化" /></a>
</div>

</details>

## VI Radio

按住 **⌥Q** 打开。下方键盘示意图展示的是计划中的操作方式；当前版本尚未将 **W** 用于 HUD 页面导航。当前操作方式请参阅 [VI Radio 指南](docs/VI_RADIO.md#中文)。

<p align="center"><a href="assets/screenshots/vi-radio-hud.webp"><img src="assets/screenshots/vi-radio-hud.webp" width="100%" alt="VI radio 全屏电台选择器与 HUD"></a></p>

![VI radio 键盘操作：Option + Q 打开选择器，反引号、Tab 和左右方向键切换电台，W 循环切换 HUD 页面，上下方向键切换类别。](assets/keyboard-controls.svg)

## 全球可用性

直播电台的可用性取决于电台及网络环境。如果某个电台无法播放，可先尝试其他电台，判断问题是否仅出现在单个音源。

VI Radio 的 ON DEMAND 目前使用 YouTube 音源，部分地区可能无法直接访问和播放。

我正在与不同地区的内容创作者沟通，尝试接入更多音源，希望让世界各地的电台爱好者与 GTA 粉丝都能体验 Radio DIAL 的完整功能。

## 文档与许可

未保存过偏好时，使用统计分享默认开启。可在 **设置 → 隐私** 关闭，升级会保留你的关闭设置。[隐私说明](docs/PRIVACY.md#中文)

[源码构建](docs/BUILD.md#中文) · [发布流程](docs/RELEASING.md#中文) · [Self Radio 实现](SELF_RADIO.md) · [反馈问题](https://github.com/rogeryeoh49-bot/Radio-DIAL/issues)

源码采用 [MIT 许可](LICENSE)。[Barlow](Resources/Barlow-OFL.txt) 和 [Punctum](Resources/Punctum-OFL.txt) 字体采用 SIL OFL。第三方媒体和品牌权利归各自所有者。
