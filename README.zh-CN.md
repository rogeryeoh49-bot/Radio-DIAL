<div align="center">
  <img src="https://readme-typing-svg.demolab.com/?font=VT323&size=70&duration=5000&pause=8000&color=39FF14&background=000000&center=true&vCenter=true&width=1000&height=80&lines=macOS+%E7%BD%91%E7%BB%9C%E6%94%B6%E9%9F%B3%E6%9C%BA" />
</div>

<div align="center">
  <a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/02.jpg"><img src="assets/screenshots/02.jpg" width="52.3%" align="bottom" alt="VI radio 的电台列表，包含 Self Radio" /></a>&thinsp;<a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/03.jpg"><img src="assets/screenshots/03.jpg" width="47.1%" align="bottom" alt="显示专辑封面的 Cover Flow" /></a><br>
  <a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/04.jpg"><img src="assets/screenshots/04.jpg" width="48%" align="top" alt="银色 FR-01 Receiver 主题" /></a>&thinsp;<a href="https://raw.githubusercontent.com/rogeryeoh49-bot/Radio-DIAL/main/assets/screenshots/05.jpg"><img src="assets/screenshots/05.jpg" width="51.4%" align="top" alt="Radio DIAL 电台浏览器和音频可视化" /></a>
</div>

<div align="center"><a href="README.md">English</a> · <strong>简体中文</strong></div>

<h1 align="center">Radio DIAL</h1>
<p align="center">免费开源的 macOS 网络电台播放器，支持全球直播电台、播客和 On Demand。</p>
<p align="center"><strong>No subscriptions. No paywalls. Just radio.</strong></p>
<p align="center"><a href="https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/latest">下载 macOS 版</a> · <a href="docs/USER_GUIDE.md#中文">使用指南</a> · <a href="https://github.com/rogeryeoh49-bot/Radio-DIAL/releases">历史版本</a></p>

## 功能

- **直播电台和播客** — 搜索全球网络电台、收藏常听的频道、播放播客，或即时和定时录制电台。
- **VI Radio** — 在当前应用上打开全屏调谐界面，用键盘切换 RADIO、ON DEMAND 和 VEHICLE，操作时有动画和音效反馈。
- **On Demand** — 播放由 YouTube 提供内容的电台，搜索节目表；可调整悬浮播放器尺寸或将它停靠到屏幕边缘。
- **Self Radio** — 识别其他应用的音频活动，并显示受支持播放器提供的曲目信息和封面。
- **车辆控制与仪表** — 调整 Mac 支持的屏幕亮度、键盘背光、Night Shift、防自动睡眠、锁屏和音频输出；在 HUD 查看机型、电源、处理器负载、内存和电台状态。
- **个性化** — 选择主题，使用 Cover Flow 或 FR-01 Receiver，调整模糊、均衡器和睡眠定时，并可在下次启动时恢复上次的播放来源。

## 安装

v2.4.0 适用于 macOS 14 及以上的 Apple 芯片 Mac。Intel Mac 可下载前一版[通用版本](https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/tag/v2.3.9)。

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
2. 右键点击电台，将它加入收藏。
3. 按住 **⌥Q** 打开 VI Radio，在当前应用中浏览电台。

## v2.4.0 更新

**首个完整功能版本。** 这一版把直播电台、On Demand、Self Radio 和车辆控制放进同一个播放器。兼容的旧版会通过 Sparkle 收到关键更新。

查看 [v2.4.0 发布说明](https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/tag/v2.4.0)。

## VI Radio

按住 **⌥Q** 打开，左右键切台，上下键切换类别，**W** 切换 HUD 页面。[VI Radio 指南](docs/VI_RADIO.md#中文)

<p align="center"><a href="assets/screenshots/vi-radio-hud.webp"><img src="assets/screenshots/vi-radio-hud.webp" width="100%" alt="VI radio 全屏电台选择器与 HUD"></a></p>

![VI radio 键盘操作：Option + Q 打开选择器，反引号、Tab 和左右方向键切换电台，W 循环切换 HUD 页面，上下方向键切换类别。](assets/keyboard-controls.svg)

## 文档与许可

未保存过偏好时，使用统计分享默认开启。可在 **设置 → 隐私** 关闭，升级会保留你的关闭设置。[隐私说明](docs/PRIVACY.md#中文)

[源码构建](docs/BUILD.md#中文) · [发布流程](docs/RELEASING.md#中文) · [Self Radio 实现](SELF_RADIO.md) · [反馈问题](https://github.com/rogeryeoh49-bot/Radio-DIAL/issues)

源码采用 [MIT 许可](LICENSE)。[Barlow](Resources/Barlow-OFL.txt) 和 [Punctum](Resources/Punctum-OFL.txt) 字体采用 SIL OFL。第三方媒体和品牌权利归各自所有者。
